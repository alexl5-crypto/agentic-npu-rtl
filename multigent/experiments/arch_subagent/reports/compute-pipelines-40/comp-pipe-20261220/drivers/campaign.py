"""Queue verified stand-alone U280 implementations using each control's physical recipe."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from zoneinfo import ZoneInfo
import os,sys,fcntl,shutil,time,re,json,traceback
from inventory import base,repo
sys.path.insert(0,str(repo))
from multigent.comp_pipe import bench
from multigent.comp_pipe.repair import check
from multigent.comp_pipe.study import save
from multigent.tools.vivado import run_bundle,tcl_word
from multigent.agents.source_checks import sv_port_names
refs=bench.read(base/'references.json')
def now():return datetime.now(ZoneInfo("America/Chicago")).isoformat(timespec='seconds')
def say(*words):print(now(),*words,flush=True)
def candidates():
    return sorted((w for w in (base/'runs').glob('*/*') if w.is_dir() and w.parent.name in refs and re.fullmatch('lego-r[0-9]+|control-fixed',w.name)),
        key=lambda w:(w.name!='control-fixed',w.parent.name.startswith('b000'),w.parent.name,w.name))
def prepare(w):
    case=w.parent.name
    ctrl=base/'controls'/case
    orig=refs[case]
    cfg=bench.read(w/'experiment.json')
    assert cfg['case']==case and w.name==cfg['arm'] and cfg['placement']=='automatic'
    assert (w/'guide.txt').stat().st_size>60
    assert bench.digest(ctrl/'request.md')==orig['request_sha256']
    if not (w/'request.md').exists():shutil.copy2(ctrl/'request.md',w/'request.md')
    assert bench.digest(w/'request.md')==orig['request_sha256']
    v=bench.read(w/'verification.json')
    assert v['status']=='PASS' and v['rtl']==bench.rtl_hashes(w/'rtl')
    assert v['testbench_sha256']==bench.digest(Path(v['testbench']))
    m=bench.read(ctrl/'manifest.json')
    assert bench.digest(ctrl/'manifest.json')==bench.read(ctrl/'result.json')['manifest_sha256']
    assert all(bench.digest(ctrl/f)==h for f,h in m['files'].items())
    top=m['top_module']
    def ports(folder):
        contents='\n'.join(f.read_text() for f in (folder/'rtl').rglob('*.sv'))
        return sv_port_names(contents,top)
    assert ports(ctrl) and ports(w)==ports(ctrl), (ports(ctrl),ports(w))
    p=w/'physical'
    p.mkdir()
    shutil.copytree(w/'rtl',p/'rtl')
    if (ctrl/'constraints.xdc').exists():shutil.copy2(ctrl/'constraints.xdc',p)
    script=(ctrl/'run.tcl').read_text()
    old=re.search('^read_verilog -sv .*$',script,re.M)
    assert old
    cmds=''.join('read_verilog -sv '+tcl_word('rtl/'+n)+'\n' for n in bench.rtl_hashes(p/'rtl'))
    script=script[:old.start()]+cmds+re.sub('^read_verilog -sv [^\n]*\n','',script[old.start():],flags=re.M)
    expected=m['config'].get('rtl_integrity_requirements',{}).get('modeled_dsp')
    if expected:
        assert 'set npu_synth_dsp_count' in script and script.count('\nopt_design\n')==1
        script=script.replace('\nopt_design\n',f'\nif {{$npu_synth_dsp_count != {expected}}} {{error "MAC_MAPPING: expected {expected} DSPs, got $npu_synth_dsp_count"}}\nopt_design\n')
    (p/'run.tcl').write_text(script)
    m['files']={str(f.relative_to(p)):bench.digest(f) for f in p.rglob('*') if f.is_file()}
    m['verification']=v
    assert m['files'].get('constraints.xdc')==bench.read(ctrl/'manifest.json')['files'].get('constraints.xdc')
    for name in m['files']:
        if name.endswith(('.sv','.xdc','.tcl')):
            assert not re.search(r'(?i)\b(create_pblock|resize_pblock|add_cells_to_pblock|user_slr_assignment|rloc|set_false_path|set_multicycle_path)\b|set_property\s+(?:BEL|LOC)\b',(p/name).read_text()),name
    save(p/'manifest.json',m)
    save(w/'release.json',dict(time=now(),placement='automatic',manifest=bench.digest(p/'manifest.json'),source=orig,guide=bench.digest(w/'guide.txt'),experiment=bench.digest(w/'experiment.json')))
    say('Queued',case,w.name)
def validate(w):
    r=check(w)
    p=w/'physical'
    m=bench.read(p/'manifest.json')
    config=m['config']
    assert config==bench.read(base/'controls'/w.parent.name/'manifest.json')['config']
    assert bench.read(w/'release.json')['manifest']==r['manifest_sha256']
    metrics=dict(r['metrics'])
    limits=config.get('ppa_requirements',{})
    if 'uram' in limits:
        mat=re.search(r'^\s*\|\s*URAM\s*\|\s*([\d,]+)',(p/'utilization.rpt').read_text(),re.M)
        assert mat,'URAM resource line missing'
        metrics['uram']=int(mat[1].replace(',',''))
    ok=all(metrics[k]<=lim['max'] for k,lim in limits.items() if 'max' in lim)
    if config.get('rtl_integrity_requirements'):ok=ok and metrics['dsp']==config['rtl_integrity_requirements']['modeled_dsp']
    return dict(status=r['status'],metrics=metrics,area_ok=ok)
def job(w):
    try:
        p=w/'physical'
        if not (w/'release.json').exists():prepare(w)
        with bench.physical_slot(w):
            v=bench.read(w/'verification.json')
            assert bench.rtl_hashes(p/'rtl')==bench.rtl_hashes(w/'rtl')==v['rtl']
            assert bench.digest(p/'manifest.json')==bench.read(w/'release.json')['manifest']
            save(w/'worker.json',dict(pid=os.getpid(),start=now()))
            say('Vivado',w.parent.name,w.name)
            r=run_bundle(p,executable=bench.VIVADO,timeout=43200)
            save(w/'physical-result.json',r)
            v=validate(w) if r['status'] in ['PASS','TIMING_FAILED'] else dict(status=r['status'],metrics=None,error=r.get('error'))
            save(w/'validated.json',dict(**v,finished=now()))
            say('Returned',w.parent.name,w.name,r['status'],r.get('metrics'))
    except Exception:
        (w/'driver-error.log').write_text(traceback.format_exc())
        traceback.print_exc()
def run(slots):
    os.environ['COMP_PIPE_EDA_SLOTS']=str(slots)
    with (base/'queue.lock').open('a') as lock, ThreadPoolExecutor(max_workers=slots) as pool:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        assigned=set()
        while True:
            for w in candidates():
                if w in assigned or (w/'driver-error.log').exists() or (w/'worker.json').exists():continue
                if all((w/n).exists() for n in ['verification.json','guide.txt','experiment.json']):
                    assigned.add(w);pool.submit(job,w)
            if (base/'close-queue').exists():break
            time.sleep(12)
if __name__=='__main__':run(int(sys.argv[1]) if len(sys.argv)>1 else 3)
