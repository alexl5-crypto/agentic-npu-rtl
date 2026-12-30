from collections import Counter
import json, os, re, subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from multigent.comp_pipe.bench import rtl_hashes
from multigent.comp_pipe.study import save

root=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs')
verilator=Path('/home/alex/agentic-npu-rtl-team-20261120/.venv/lib/python3.12/site-packages/verilator')
signatures={
    'b0001-01-qkv': ('b0001_01_qkv_top', {
        'cp_indexed_readout': [('ROWS','COLS','WORD_W','TILE_ROWS','TILE_COLS'), {(32,48,48,4,4):3}],
        'cp_systolic_skew': [('LANES','DATA_W'), {(32,16):3,(48,16):3}],
    }),
    'b0001-02-attention': ('b0001_02_attention_top', {
        'cp_load_dispatch': [('CMD_W','DESTS','DEST_W'), {(532,4,2):1}],
    }),
    'b0001-06-gru': ('b0001_06_gru_top', {'cp_operand_broadcast': [('WORD_W','GROUPS'), {(256,12):3}]}),
    'b0001-09-two-tower': ('b0001_09_two_tower_top', {'cp_operand_broadcast': [('WORD_W','GROUPS'), {(256,16):2}]}),
    'b0002-07-lstm': ('b0002_07_lstm_top', {'cp_operand_broadcast': [('WORD_W','GROUPS'), {(256,8):4}]}),
    'n12-11-csr-spmv32x256': ('compute_top', {'cp_csr_gather_sum': [('LANES','NZ_ADDR_W','COL_W','DATA_W','ACC_W','META_W'), {(4,9,8,16,48,7):1}]}),
}

def cells(node):
    for key, item in node.items():
        if key.endswith('p') and isinstance(item, list):
            for child in item:
                if isinstance(child,dict):
                    if child['type']=='CELL':
                        yield child
                    else:
                        yield from cells(child)

def parameter(value):
    constant=value['valuep'][0]['name']
    match=re.fullmatch(r"\d+'s?([bdho])([0-9a-fA-F]+)",constant)
    return int(match[2], {'b':2,'h':16,'d':10,'o':8}[match[1]]) if match else int(constant)

for case,(top,targets) in signatures.items():
    folder=root/case/'fixed-source'; rtl=folder/'rtl'
    if not rtl.is_dir():
        print(case,'awaiting assembly');continue
    with TemporaryDirectory() as temp:
        tree=Path(temp)/'tree.json'
        command=[str(verilator/'bin/verilator'),'--json-only','--sv','-Wno-fatal','--top-module',top,
                 '--json-only-output',str(tree),'--json-only-meta-output',str(Path(temp)/'meta.json'),
                 *map(str,sorted(rtl.glob('*.sv')))]
        result=subprocess.run(command,env=dict(os.environ,VERILATOR_ROOT=str(verilator)),
                              text=True,capture_output=True,timeout=150)
        if result.returncode: raise RuntimeError(result.stderr)
        mods={m['addr']:m for m in json.loads(tree.read_text())['modulesp'] if m['type']=='MODULE'}
    starting=[k for k,v in mods.items() if v.get('level')==1 and v['origName']==top]
    assert len(starting)==1
    counts={name:Counter() for name in targets}
    def visit(key):
        module=mods[key]; name=module['origName']
        if name in targets:
            required,_=targets[name]
            passed={n['name']:parameter(n) for n in module['stmtsp'] if n.get('isGParam')}
            counts[name][tuple(passed[k] for k in required)]+=1
        for instance in cells(module):
            visit(instance['modp'])
    visit(starting[0])
    receipt={}
    for name,(required, expected) in targets.items():
        assert counts[name]==expected,(case,name,counts[name],expected)
        receipt[name]=[{'parameters':dict(zip(required,value)), 'instances':count}
                       for value,count in counts[name].items()]
    save(folder/'elaborated-profile.json',{'top':top,'rtl':rtl_hashes(rtl),'profile':receipt})
    print(case,receipt)
