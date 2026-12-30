"""Rebuild the exact local QKV candidate with only its engine placement policy removed."""
from pathlib import Path
import difflib, re, shutil
from multigent.comp_pipe import bench
from multigent.comp_pipe.study import save
root = Path(__file__).resolve().parents[1]
case = 'b0001-01-qkv'
old = Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215')/'runs'/case/'consumer-local-codex-r01'
w = root/'runs'/case/'same-rtl-auto-place'
w.mkdir(parents=True,exist_ok=False)
m = bench.read(old/'physical/manifest.json')
assert all(bench.digest(old/'physical'/n)==h for n,h in m['files'].items())
assert m['verification']==bench.read(old/'verification.json')
assert bench.rtl_hashes(old/'physical/rtl')==m['verification']['rtl']
shutil.copytree(old/'physical/rtl',w/'rtl')
for fn in ['request.md','verification.json','source-check.json',*m['protocol_verification_sha256']]:
    f=old/fn
    if fn.endswith('verification.json'):
        test=bench.read(f)
        assert test['status']=='PASS' and test['rtl']==bench.rtl_hashes(w/'rtl')
        assert bench.digest(Path(test['testbench']))==test['testbench_sha256']
        if fn!='verification.json': assert bench.digest(f)==m['protocol_verification_sha256'][fn]
    (w/fn).parent.mkdir(parents=True,exist_ok=True)
    shutil.copy2(f,w/fn)
save(w/'experiment.json',dict(case=case,arm='same RTL, automatic placement',author='Codex local',comparison_arm=str(old),
       unchanged_verified_rtl=True,placement='Vivado automatic',source_manifest_sha256=bench.digest(old/'physical/manifest.json')))
out=bench.prepare(w)
fixed=bench.read(out/'manifest.json')
assert fixed['config']==m['config']
for name in ['consumer-local-pre-route.tcl']:
    shutil.copy2(old/'physical'/name,out/name)
    fixed['files'][name]=bench.digest(out/name)
tcl=out/'run.tcl'
source=(old/'physical/run.tcl').read_text()
unconstrained=''.join(line for line in source.splitlines(keepends=True) if line.strip() not in {'source engine-slrs.tcl','qkv_constrain_engine_placement','qkv_check_engine_placement'})
assert tcl.read_text().replace('\nroute_design\n','\nsource consumer-local-pre-route.tcl\nroute_design\n')==unconstrained
tcl.write_text(unconstrained)
assert not re.search('pblock|engine-slrs|qkv_.*_placement|USER_SLR_ASSIGNMENT',unconstrained,flags=re.I)
fixed['files']['run.tcl']=bench.digest(tcl)
fixed['protocol_verification_sha256']=m['protocol_verification_sha256']
assert {k for k in m['files'] if m['files'][k]!=fixed['files'].get(k)}=={'engine-slrs.tcl','run.tcl'}
assert fixed['files'].keys()==m['files'].keys()-{'engine-slrs.tcl'}
save(out/'manifest.json',fixed)
(w/'removed-placement.diff').write_text(''.join(difflib.unified_diff(source.splitlines(True),unconstrained.splitlines(True),fromfile='pinned/run.tcl',tofile='automatic/run.tcl')))
cmp=bench.read(w/'comparison.json')
cmp.update(treatment_manifest_sha256=bench.digest(out/'manifest.json'),same_rtl_comparison=str(old),same_rtl_pinned_status=bench.read(old/'physical-result.json')['status'])
save(w/'comparison.json',cmp)
print(w,(w/'removed-placement.diff').read_text())

