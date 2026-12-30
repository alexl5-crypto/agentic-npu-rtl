"""Validate placement policy and physical provenance without launching tools."""
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import importlib.util, json, shutil, re
from multigent.comp_pipe import bench
from multigent.comp_pipe.study import save
root=Path(__file__).resolve().parents[1]
old=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215')
spec=importlib.util.spec_from_file_location('local_relaunch',old/'drivers/consumer_local_relaunch.py')
driver=importlib.util.module_from_spec(spec)
spec.loader.exec_module(driver)
qkv='b0001-01-qkv'
prior=old/'runs'/qkv/'consumer-local-codex-r01'
guide=driver.automatic_placement_guide(prior)
assert 'floorplan' not in guide and 'in each SLR' not in guide and 'automatic placement' in guide
with TemporaryDirectory() as td:
    trial=Path(td)/'sample'
    trial.mkdir()
    for item in ['experiment.json','verification.json','locality-candidate-check/verification.json']:
        (trial/item).parent.mkdir(exist_ok=True)
        shutil.copy2(prior/item,trial/item)
    shutil.copytree(prior/'rtl',trial/'rtl')
    driver.paths=lambda c:(trial,prior.parent/'engine-slrs/physical')
    driver.prepare(qkv)
    assert (trial/'physical/run.tcl').read_bytes()==(root/'runs'/qkv/'same-rtl-auto-place/physical/run.tcl').read_bytes()
    assert not (trial/'physical/engine-slrs.tcl').exists()
    print("Relaunch driver dry run reproduced placement-only replay Tcl.")
jobs=[]
for fp in sorted(root.glob('runs/*/*/physical/manifest.json')):
    if fp.parent.parent.name not in {"consumer-local-codex-r02","same-rtl-auto-place"}:continue  # keep the 13 original trials frozen
    p=fp.parent
    w=p.parent
    c=w.parent.name
    m=bench.read(fp)
    archive,attempt,refs=bench.locate(c)
    with ZipFile(archive) as z:
        ref=json.loads(z.read(attempt+'/manifest.json'))
        assert ref['config']==m['config'] and ref['top_module']==m['top_module']
        assert ref['files'].get('constraints.xdc')==m['files'].get('constraints.xdc')
    v=bench.read(w/'verification.json')
    assert v['status']=='PASS' and bench.digest(Path(v['testbench']))==v['testbench_sha256']
    assert v==m['verification'] and v['rtl']==bench.rtl_hashes(p/'rtl')==bench.rtl_hashes(w/'rtl')
    for name,h in m['files'].items():
        assert bench.digest(p/name)==h
        if name.endswith(('.sv','.xdc','.tcl')):
            assert not re.search(r'\b(create_pblock|resize_pblock|add_cells_to_pblock|USER_SLR_ASSIGNMENT|RLOC|engine-slrs\.tcl|qkv_constrain_engine_placement|qkv_check_engine_placement)\b|set_property\s+(?:BEL|LOC)\b',(p/name).read_text(),re.I)
    assert bench.read(w/'comparison.json')['treatment_manifest_sha256']==bench.digest(fp)
    for extra in [w/'protocol-verification.json',w/'locality-candidate-check/verification.json']:
        if extra.is_file():
            x=bench.read(extra)
            assert x['status']=='PASS' and x['rtl']==v['rtl']
            for filename,h in x.get('evidence_sha256',{}).items(): assert bench.digest(w/filename)==h
    if (w/'release.json').exists():
        assert bench.read(w/'release.json')['manifest']==bench.digest(fp)
    else:assert w.name=='same-rtl-auto-place'
    jobs.append(dict(case=c,arm=w.name,manifest_sha256=bench.digest(fp),target=m['config']['part'],period_ns=m['config']['period_ns'],rtl_sha256=v['rtl'],control_sha256=bench.digest(archive),archived_wns_ns=refs,verification_status=v['status'],physical_path=str(p)))
    print(c,w.name, 'automatic, matched target, simulation and implementation inputs verified')
assert len(jobs)==13 and len({j['case'] for j in jobs})==12
save(root/'verified-inputs.json',dict(placement='automatic',jobs=jobs))

