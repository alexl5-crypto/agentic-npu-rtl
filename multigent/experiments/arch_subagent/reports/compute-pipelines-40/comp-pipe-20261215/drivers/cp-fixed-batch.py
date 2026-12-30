from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import json
from shutil import copy2,copytree
import subprocess, sys

root=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs')
lib=Path('multigent/comp_pipe')
entries={
'n12-04-compact32':('compact32',['cp_compact_tree','cp_credit_sink']),
'n12-02-image-window3x3':('image_window3x3',['cp_window_sum3x3','cp_credit_sink']),
'n12-10-byte-rle8':('byte_rle8',['cp_byte_rle','cp_compact_tree','cp_credit_sink']),
'n12-11-csr-spmv32x256':('csr_spmv32x256',['cp_csr_gather_sum']),
'b0001-01-qkv':('qkv',['cp_indexed_readout','cp_credit_sink','cp_systolic_skew']),
'b0001-06-gru':('gru',['cp_operand_broadcast']),
'b0001-02-attention':('attention',['cp_load_dispatch','cp_elastic_stage']),
'b0002-07-lstm':('lstm',['cp_operand_broadcast']),
'b0001-09-two-tower':('two_tower',['cp_operand_broadcast']),
}
def run(case):
    spec=entries[case]
    workspace=root/case/'fixed-source'
    try:
        workspace.mkdir()
    except FileExistsError:
        print(case, 'already staged; see the existing run receipts', flush=True)
        return
    rtl=workspace/'rtl'; rtl.mkdir()
    for path in (lib/'adapters'/spec[0]).glob('*.sv'):
        copy2(path, rtl/path.name)
    for name in spec[1]:
        copy2(lib/'rtl'/f'{name}.sv',rtl/f'{name}.sv')
    (workspace/'experiment.json').write_text(json.dumps({
        'case':case,'arm':'fixed-source component pilot','components':spec[1],
    })+'\n')
    for step in ('verify','prepare','implement'):
        with (workspace/f'{step}.log').open('w') as log:
            result=subprocess.run([sys.executable,'-m','multigent.comp_pipe.bench',step,str(workspace)],stdout=log,stderr=subprocess.STDOUT)
        if result.returncode:
            print(case,step,'ERROR',flush=True)
            return
    print(case,'DONE',flush=True)
with ThreadPoolExecutor(max_workers=2) as pool:
    list(pool.map(run,sys.argv[1:] or list(entries)))
