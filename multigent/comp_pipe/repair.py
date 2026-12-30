"""Materialize and implement one local component-rebinding pass on verified RTL."""
from pathlib import Path
from datetime import datetime
import argparse, shutil, re, os, traceback
from concurrent.futures import ThreadPoolExecutor
from multigent.comp_pipe import bench
from multigent.comp_pipe.study import save
from multigent.comp_pipe.integration import read_catalog
from multigent.comp_pipe.timing_rules import RULES, classify, paths
from multigent.tools.vivado import import_result, run_bundle

def check(w):
    p=w/'physical'
    v=bench.read(w/'verification.json')
    m=bench.read(p/'manifest.json')
    if not (v==m['verification'] and v['status']=='PASS' and
        v['rtl']==bench.rtl_hashes(w/'rtl')==bench.rtl_hashes(p/'rtl') and
        v['testbench_sha256']==bench.digest(Path(v['testbench']))):
        raise ValueError('Simulation evidence mismatch')
    cfg=dict(m['config'])
    if cfg.get('xdc'): cfg['xdc']=str(p/'constraints.xdc')
    return import_result(p,w/'rtl',cfg)

def choose(parent, target):
    r=check(parent)
    report=(parent/'physical/critical_paths.rpt').read_text()
    key=classify(report,r['metrics']['wns_ns'],target)
    if not key:
        raise ValueError('No supported timing repair for this report')
    return key,r,paths(report)

def assemble(parent, w, target):
    key,r,sample=choose(parent,target)
    old,new,advice=RULES[key]
    lib=bench.LIB
    catalog,sources=read_catalog(lib/'catalog.json')
    lookup={m['module']:m for m in catalog['components']}
    conf=bench.read(parent/'experiment.json')
    # The timing signature alone never authorizes editing an unfamiliar PE or protocol.
    if old not in conf['components']:
        raise ValueError('Signature has no matching source component')
    if key=='tile-address':
        if not {'cp_wave_stereo_engine','cp_p4_tracking_pair','cp_indexed_readout'}.issubset(conf['components']):
            raise ValueError('Need the known two-coordinate tracking adapter and wave grid')
        # The byte check below binds the only approved geometry and its one-slot protocol.
        pair=(parent/'rtl/cp_p4_tracking_pair.sv').read_text()
        if ".PAD_COLUMNS(1'b1)" not in pair or '.ROWS(48),.COLS(48)' not in pair:
            raise ValueError('Tile selector requires the directly addressed 48x48 grid')
    for mod in conf['components']:
        src=parent/'rtl'/f'{mod}.sv'
        if src.read_bytes() != (lib/'rtl'/src.name).read_bytes():
            raise ValueError(f'Unexpected component version {mod}')
    rtl=w/'rtl'
    rtl.mkdir()
    for src in (parent/'rtl').glob('*.sv'):
        shutil.copy2(src,rtl/src.name)
    # Rebind one live instance. Never rewrite the archived RTL or a catalog file.
    instances=[]
    for fn in rtl.glob('*.sv'):
        if fn.stem==old: continue  # Exclude the reusable module declaration.
        text=fn.read_text()
        updated,count=re.subn(r'\b'+old+r'(?=\s*#\s*\()',new,text)
        if count:
            instances.append((fn,count,updated))
    if len(instances)!=1 or instances[0][1]!=1:
        raise ValueError('Need one unambiguous parameterized binding')
    fn,_,updated=instances[0]
    fn.write_text(updated)
    if key=='tile-address':
        (rtl/f'{old}.sv').unlink()
    if key=='wave-clear':
        for mod in (old,'cp_p3_stereo_pe'):
            (rtl/f'{mod}.sv').unlink()
    selected={}
    def bind(name):
        if name in selected: return
        entry=lookup[name]
        for dep in entry['requires']: bind(dep)
        dest=rtl/f'{name}.sv'
        if dest.exists() and dest.read_bytes()!=sources[name]:
            raise ValueError('Incompatible source collision')
        dest.write_bytes(sources[name])
        selected[name]=entry
    bind(new)
    save(w/'selection.json',dict(rule=key,previous=old,adapter=fn.name,component=new,
         components=list(selected.values()),catalog_sha256=catalog['catalog_sha256'],paths=sample,
         parent=str(parent),parent_manifest=r['manifest_sha256'],parent_wns_ns=r['metrics']['wns_ns'],
         target_to_beat_ns=target,rule_sha256=bench.digest(lib/'timing_rules.py')))
    shutil.copy2(parent/'request.md',w/'request.md')
    (w/'guide.txt').write_text(advice+'\n')
    save(w/'experiment.json',dict(case=conf['case'],arm=w.name,testbench=conf['testbench'],
        components=sorted(p.stem for p in rtl.glob('cp_*.sv')),placement='automatic',
        author='Local comp_pipe timing repair',parent=str(parent),target_to_beat_ns=target))

def implement(base,w):
    case=w.parent.name
    ctrl=base/'controls'/case
    p=bench.prepare(w)
    m=bench.read(p/'manifest.json')
    original=bench.read(ctrl/'manifest.json')
    if m['config']!=original['config'] or m['top_module']!=original['top_module'] or (
       m['files'].get('constraints.xdc')!=original['files'].get('constraints.xdc')) or (
       bench.digest(w/'request.md')!=bench.digest(ctrl/'request.md')):
        raise ValueError('Target or request changed')
    if case.endswith('-04-stereo'):
        tcl=p/'run.tcl'
        guard='if {$npu_synth_dsp_count != 4480} {error "STEREO_MAPPING: expected one DSP per MAC lane, got $npu_synth_dsp_count DSPs"}\n'
        text=tcl.read_text()
        if text.count('\nopt_design\n')!=1: raise ValueError('No single optimization boundary')
        tcl.write_text(text.replace('\nopt_design\n','\n'+guard+'opt_design\n'))
        m['files']['run.tcl']=bench.digest(tcl)
        save(p/'manifest.json',m)
        c=bench.read(w/'comparison.json')
        save(w/'comparison.json',{**c,'treatment_manifest_sha256':bench.digest(p/'manifest.json')})
    for f in m['files']:
        if f.endswith(('.sv','.tcl','.xdc')) and re.search(
            r'(?i)\b(create_pblock|resize_pblock|add_cells_to_pblock|user_slr_assignment|rloc|set_false_path|set_multicycle_path)\b|set_property\s+(?:BEL|LOC)\b',(p/f).read_text()):
            raise ValueError('Unexpected placement constraint or timing exception')
    if bench.rtl_hashes(p/'rtl')!=m['verification']['rtl']:raise ValueError('Unverified source')
    with bench.physical_slot(w):
        save(w/'worker.json',dict(pid=os.getpid(),start=datetime.now().astimezone().isoformat(),
             manifest=bench.digest(p/'manifest.json'),driver=bench.digest(Path(__file__))))
        print(datetime.now(),case,'Launching Vivado',flush=True)
        r=run_bundle(p,executable=bench.VIVADO,timeout=43200)
        save(w/'physical-result.json',r)
    if r['status'] in {'PASS','TIMING_FAILED'}:
        r=check(w)
        metrics=r['metrics']
        thresholds=m['config'].get('ppa_requirements',{})
        gates=all(metrics[k]<=limit['max'] for k,limit in thresholds.items() if 'max' in limit)
        if case.endswith('-04-stereo'): gates=gates and metrics['dsp']==4480
        target=bench.read(w/'experiment.json')['target_to_beat_ns']
        passed=r['status']=='PASS' and gates and metrics['wns_ns']>target
        save(w/'verdict.json',dict(improved=passed,target_ns=target,resource_checks=gates,metrics=metrics,
             delta_ns=round(metrics['wns_ns']-target,3),sample=paths((p/'critical_paths.rpt').read_text())))
    else: save(w/'verdict.json',dict(improved=False,reason=r['status']))
    print(datetime.now(),case,bench.read(w/'verdict.json')['improved'],r.get('metrics'),flush=True)

def run(base,parent,revision):
    case=parent.parent.name
    target=max(v for v in bench.locate(case)[2] if v is not None)
    w=base/'runs'/case/revision
    w.mkdir(parents=True,exist_ok=False)
    try:
        assemble(parent,w,target)
        print(datetime.now(),case,'Selected',bench.read(w/'selection.json')['component'],flush=True)
        bench.check_simulation(w)
        print(datetime.now(),case,(w/'functional/run.log').read_text().splitlines()[0],flush=True)
        implement(base,w)
    except Exception:
        (w/'driver-error.log').write_text(traceback.format_exc())
        traceback.print_exc()
        raise

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('base',type=Path)
    parser.add_argument('parents',type=Path,nargs='+')
    parser.add_argument('--revision',default='repair-01')
    args=parser.parse_args()
    if not re.fullmatch('repair-[0-9]+',args.revision): parser.error('Expected repair-NN')
    with ThreadPoolExecutor(max_workers=2) as pool:
        futures=[pool.submit(run,args.base.resolve(),p.resolve(),args.revision) for p in args.parents]
        for f in futures: f.result()
