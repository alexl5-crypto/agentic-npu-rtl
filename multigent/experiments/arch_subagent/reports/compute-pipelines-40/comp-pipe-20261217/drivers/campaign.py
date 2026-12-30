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
cases=["toy1-d02-groups8x16","toy1-d05-dot64-500mhz","toy1-h05-argmax96","toy1-d03-gemv32x128","toy1-h04-gemv48x192","n12-06-ternary-classifier128","n12-12-affine-gemm8x8","b0001-07-lstm","b0002-06-gru","b0002-09-two-tower","b0001-01-qkv","b0001-02-attention"]
jobs={c:base/'runs'/c/'consumer-local-codex-r02' for c in cases}
replay=base/'runs/b0001-01-qkv/same-rtl-auto-place'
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
    p=bench.prepare(w)
    m=bench.read(p/'manifest.json')
    assert m['verification']==v and v['rtl']==bench.rtl_hashes(p/'rtl')
    for name in m['files']:
        if name.endswith(('.sv','.xdc','.tcl')):
            assert not re.search(r'(?i)\b(create_pblock|resize_pblock|add_cells_to_pblock|user_slr_assignment|rloc|engine-slrs\.tcl|qkv_constrain_engine_placement|qkv_check_engine_placement)\b|set_property\s+(?:BEL|LOC)\b',(p/name).read_text()),name
    control=base/'controls'/w.parent.name/'manifest.json'
    if control.exists():
        orig=bench.read(control)
        assert orig['config']==m['config'] and orig['top_module']==m['top_module']
    save(w/'release.json',dict(time=now(),placement='automatic',manifest=bench.digest(p/'manifest.json'),
        rule=bench.digest(w/'rule.md'),experiment=bench.digest(w/'experiment.json'),receipt=bench.digest(w/'verification.json')))
    print(now(),'Queued',w,m['top_module'],m['config']['period_ns'],flush=True)
def run(w):
    try:
        with bench.physical_slot(w):
            check(w)
            assert bench.read(w/'release.json')['manifest']==bench.digest(w/'physical/manifest.json')
            save(w/'worker.json',dict(start=now(),pid=os.getpid()))
            print(now(),'Implementing',w,flush=True)
            r=run_bundle(w/'physical',executable=bench.VIVADO,timeout=43200)
            save(w/'physical-result.json',r)
            print(now(),w,r['status'],r.get('metrics'),flush=True)
    except Exception:
        (w/'driver-error.log').write_text(traceback.format_exc())
        traceback.print_exc()
def state(w):
    p=w/'physical'
    if (p/'result.json').exists():return bench.read(p/'result.json')['status']
    for fn,status in [('driver-error.log','Driver error'),('physical/placed.dcp','Routing or reporting'),('physical/synthesized.dcp','Optimizing or placing'),('physical/vivado.log','Synthesis'),('worker.json','Starting Vivado'),('release.json','Queued for Vivado'),('verification.json','Verified'),('functional','Verifying')]:
        if (w/fn).exists():return status
    return 'Preparing RTL'
def report():
    refs=bench.read(base/'references.json')
    lines=['# Automatic placement runs on the U280','',f'Updated {now()}.','',
      'The first row isolates the QKV placement change. Ten additional workloads and fresh QKV and Attention revisions use the local Codex agent. Three Vivado slots serve verified candidates. Timing values are in ns. Earlier baselines had static checks only. Only legal routes receive timing scores.','',
      '| Workload | Arm | Status | First WNS | Ordinary round one | New WNS | New hold slack | Δ WNS vs first |','|---|---|---|---:|---:|---:|---:|---:|']
    for w in [replay,*jobs.values()]:
        c=w.parent.name
        kind='Same RTL' if w==replay else 'Local agent'
        status=state(w)
        r=bench.read(w/'physical/result.json')['metrics'] if status in ['PASS','TIMING_FAILED'] else {}
        a,b=refs[c]
        x=r.get('wns_ns')
        fmt=lambda n:'—' if n is None else f'{n:+.3f}'
        lines.append('| '+' | '.join([f'[{c}]({w})',kind,status,*map(fmt,[a,b,x,r.get('whs_ns'),x-a if x!=None and a!=None else None])])+' |')
    temp=base/f'status-{os.getpid()}.tmp'
    temp.write_text('\n'.join(lines)+'\n')
    temp.replace(base/'STATUS.md')
def run_queue():
    submitted=set()
    last=0
    with ThreadPoolExecutor(max_workers=12) as pool:
        while True:
            for w in jobs.values():
                if w in submitted or (w/'driver-error.log').exists() or (w/'physical/result.json').exists(): continue
                if (w/'release.json').exists():
                    submitted.add(w)
                    pool.submit(run,w)
            try:
                report()
                if time.time()-last>=3600:
                    print(now(),'Hourly poll',[(w.parent.name,state(w)) for w in [replay,*jobs.values()]],flush=True)
                    last=time.time()
            except (OSError,ValueError):traceback.print_exc()
            if all((w/'physical/result.json').exists() or (w/'driver-error.log').exists() for w in [replay,*jobs.values()]):break
            if (base/'stop-submissions').exists():break
            time.sleep(20)
    report()
if __name__=='__main__':
    if sys.argv[1]=='run':run_queue()
    elif sys.argv[1]=='release':
        for c in sys.argv[2:]:release(jobs[c])
    elif sys.argv[1]=='init':save(base/'references.json',{c:bench.locate(c)[2] for c in cases})
    report()
