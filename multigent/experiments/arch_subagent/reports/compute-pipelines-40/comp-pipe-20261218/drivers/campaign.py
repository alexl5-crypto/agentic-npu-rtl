"""Run verified local RTL against original constraints, with automatic placement."""
from pathlib import Path
from datetime import datetime
from zoneinfo import ZoneInfo
from concurrent.futures import ThreadPoolExecutor
import os, sys, time, traceback, re, shutil
from multigent.comp_pipe import bench
from multigent.comp_pipe.study import save
from multigent.tools.vivado import run_bundle
base=Path(__file__).resolve().parents[1]
refs=bench.read(base/'references.json')
stereo_check='if {$npu_synth_dsp_count != 4480} {error "STEREO_MAPPING: expected one DSP per MAC lane, got $npu_synth_dsp_count DSPs"}\n'
def needs_stereo_check(w):
    return w.parent.name.endswith('-04-stereo') and w.name!='consumer-local-codex-r01'
def all_jobs():
    return [w for c in refs for w in sorted((base/'runs'/c).glob('consumer-local-codex-r*'))]
def now():return datetime.now(ZoneInfo('America/Chicago')).strftime('%Y-%m-%d %H:%M:%S %Z')
def check(w):
    v=bench.read(w/'verification.json')
    assert v['status']=='PASS' and v['rtl']==bench.rtl_hashes(w/'rtl')
    assert bench.digest(Path(v['testbench']))==v['testbench_sha256']
    assert bench.read(w/'experiment.json')['case']==w.parent.name
    return v
def release(w):
    v=check(w)
    assert not (w/'release.json').exists()
    if not (w/'request.md').exists():shutil.copy2(base/'controls'/w.parent.name/'request.md',w/'request.md')
    shutil.copy2(base/'drivers/consumer-local-rule.md',w/'rule.md')
    assert w.parent.parent==base/'runs' and w.parent.name in refs
    assert bench.read(w/'experiment.json')['arm']==w.name
    assert (w/'guide.txt').stat().st_size>80
    with (w/'rule.md').open('a') as f:f.write('\n## Workload instructions\n\n'+(w/'guide.txt').read_text())
    p=bench.prepare(w)
    m=bench.read(p/'manifest.json')
    if needs_stereo_check(w):
        tcl=p/'run.tcl'
        text=tcl.read_text()
        assert text.count('\nopt_design\n')==1 and 'set npu_synth_dsp_count' in text
        tcl.write_text(text.replace('\nopt_design\n','\n'+stereo_check+'opt_design\n'))
        m['files']['run.tcl']=bench.digest(tcl)
        save(p/'manifest.json',m)
        comparison=bench.read(w/'comparison.json')
        comparison.update(treatment_manifest_sha256=bench.digest(p/'manifest.json'),
                          post_synth_check='One DSP per each of 2 x 40 x 56 concurrent stereo MACs')
        save(w/'comparison.json',comparison)
    assert m['verification']==v and v['rtl']==bench.rtl_hashes(p/'rtl')
    for name in m['files']:
        if name.endswith(('.sv','.xdc','.tcl')):
            assert not re.search(r'(?i)\b(create_pblock|resize_pblock|add_cells_to_pblock|user_slr_assignment|rloc|engine-slrs\.tcl|qkv_constrain_engine_placement|qkv_check_engine_placement)\b|set_property\s+(?:BEL|LOC)\b',(p/name).read_text()),name
    control=base/'controls'/w.parent.name/'manifest.json'
    if control.exists():
        orig=bench.read(control)
        assert orig['config']==m['config'] and orig['top_module']==m['top_module']
    assert orig['files'].get('constraints.xdc')==m['files'].get('constraints.xdc')
    assert bench.digest(w/'request.md')==bench.digest(control.parent/'request.md')
    save(w/'release.json',dict(time=now(),placement='automatic',manifest=bench.digest(p/'manifest.json'),
        rule=bench.digest(w/'rule.md'),experiment=bench.digest(w/'experiment.json'),receipt=bench.digest(w/'verification.json')))
    print(now(),'Queued',w,m['top_module'],m['config']['period_ns'],flush=True)
def run(w):
    try:
        with bench.physical_slot(w):
            check(w)
            r=bench.read(w/'release.json')
            for key,fn in [('manifest','physical/manifest.json'),('receipt','verification.json'),('rule','rule.md'),('experiment','experiment.json')]:
                assert r[key]==bench.digest(w/fn)
            assert not (w/'physical/result.json').exists()
            save(w/'worker.json',dict(start=now(),pid=os.getpid()))
            print(now(),'Implementing',w,flush=True)
            r=run_bundle(w/'physical',executable=bench.VIVADO,timeout=43200)
            save(w/'physical-result.json',r)
            print(now(),w,r['status'],r.get('metrics'),flush=True)
    except Exception:
        (w/'driver-error.log').write_text(traceback.format_exc())
        traceback.print_exc()
def get_status(w):
    p=w/'physical'
    if (p/'result.json').is_file():
        r=bench.read(p/'result.json')
        return r['status'],(r.get('metrics') or {})
    if (w/'driver-error.log').exists():return 'Driver error',{}
    if (p/'vivado.log').is_file():
        with (p/'vivado.log').open(errors='replace') as f:
            labels=[l.split()[1] for l in f if l.startswith('Command: ') and len(l.split())>=2]
        phases={'synth_design':'Synthesis','opt_design':'Optimization','place_design':'Placement','phys_opt_design':'Physical optimization','route_design':'Routing or reports'}
        return next((phases[l] for l in reversed(labels) if l in phases),'Vivado'),{}
    for filename,label in [('worker.json','Starting'),('release.json','Queued'),('verification.json','Verified'),('functional','Verifying')]:
        if (w/filename).exists():return label,{}
    return 'Preparing RTL',{}
def report(log=False):
    lines=['# Ten additional U280 designs · December 18','',f'Updated {now()}.','',
    'Timing values are in ns. A positive change indicates better worst setup slack. FFN and the two stereo baselines had no original route. Their comparisons use the first legal inspector replay, marked with an asterisk. Only legal routes receive timing scores. Each retry has a separate row. [Experiment notes](README.md)','',
    '| Workload | Trial | State | First routed | Ordinary round 1 | Setup | Hold | Change |','|---|---|---|---:|---:|---:|---:|---:|']
    for w in all_jobs():
        c=w.parent.name
        a,b=refs[c]
        s,m=get_status(w)
        x=m.get('wns_ns')
        fmt=lambda n:'—' if n is None else f'{n:+.3f}'
        first=fmt(a)+('∗' if c.endswith(('stereo','gated-ffn')) else '')
        vals=[f'[{c}]({w.relative_to(base)})',w.name[-3:],s,first,*map(fmt,(b,x,m.get('whs_ns'),x-a if x!=None else None))]
        lines.append('| '+' | '.join(vals)+' |')
        if log:print(c,*vals[1:])
    temp=base/f'status-{os.getpid()}.tmp'
    temp.write_text('\n'.join(lines)+'\n')
    temp.replace(base/'STATUS.md')
def start():
    pending=set()
    last=0
    with ThreadPoolExecutor(max_workers=3) as pool:
        while not (base/'stop-submissions').exists():
            jobs=all_jobs()
            for w in jobs:
                if w in pending or (w/'driver-error.log').exists() or (w/'physical/result.json').exists():continue
                if (w/'release.json').exists():
                    pending.add(w)
                    pool.submit(run,w)
            try:
                if time.time()-last>1800:
                    print(now(),'Half-hour check',flush=True)
                    report(True)
                    last=time.time()
                else:report()
            except (OSError,ValueError):traceback.print_exc()
            if all((w/'physical/result.json').exists() or (w/'driver-error.log').exists() for w in jobs) and (base/'review-complete').exists():break
            time.sleep(20)
    report()
if __name__=='__main__':
    if sys.argv[1]=='run':start()
    elif sys.argv[1]=='release':
        for arg in sys.argv[2:]:release(Path(arg).resolve())
    report(True)
