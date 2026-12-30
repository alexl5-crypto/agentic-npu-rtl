"""Stage the unchanged, passing simulation inputs for the cohort queue."""
import json, shutil
from pathlib import Path
from multigent.comp_pipe import bench
here=Path(__file__).resolve().parent
case='b0002-10-hybrid'
base=here.parents[1]
source=here/'corrected-reset'
out=base/'runs'/case/'control-fixed'
ctrl=base/'controls'/case
lego=out.parent/'lego-r01'
v=bench.read(source/'verification.json')
assert v['status']=='PASS'
assert v['rtl']==bench.rtl_hashes(source/'rtl')
assert v['testbench_sha256']==bench.digest(Path(v['testbench']))==bench.read(lego/'verification.json')['testbench_sha256']
assert {n for n,h in bench.rtl_hashes(ctrl/'rtl').items() if v['rtl'].get(n)!=h}=={'gemv_engine.sv','gemv_reduce8.sv'}
assert set(v['rtl'])==set(bench.rtl_hashes(ctrl/'rtl'))
assert 'PASS hybrid' in (source/'functional/run.log').read_text()
out.mkdir(exist_ok=False)
shutil.copytree(source/'rtl',out/'rtl')
(out/'functional').mkdir()
for f in ['compile.log','run.log']:
    shutil.copy2(source/'functional'/f,out/'functional'/f)
shutil.copy2(ctrl/'request.md',out/'request.md')
shutil.copy2(here/'control-fixed.diff',out/'correctness-only.diff')
cfg=bench.read(lego/'experiment.json')
cfg.update(arm='control-fixed',components=[],author='Local Codex minimal no-block control',
           scope='No-block inspector replay with only GEMV address and reset validity repairs. Identical full-size functional diagnostic and U280 250 MHz implementation recipe.',
           source='reports/hybrid-physical-followup-20261209/evidence.zip')
(out/'experiment.json').write_text(json.dumps(cfg,indent=2)+'\n')
(out/'guide.txt').write_text("""No-block reference with two correctness repairs, using the archived inspector replay and unchanged 4 ns target.

The synchronous read sequencer now advances its registered address together with the group counter. Each GEMV run reads groups 0 through 127 exactly once. The original sequencer doubled group 0 and dropped the final group. A one-cycle synchronous reset now clears the three valid stages of gemv_reduce8 so an aborted job cannot commit stale partial sums. The datapath, operand banks, unregistered products feeding the first pair addition, top-level interface, both 32×48 GEMMs and the 128×8 GEMV are unchanged. All 4,096 product lanes remain concurrent. The same public-interface testbench as lego-r01 checks both candidates with a 184/136 cycle schedule.

The archived implementation reached −2.044 ns, but it failed arithmetic simulation. Use this separately implemented corrected control for functional parity. See ../../../diagnostics/b0002-10-hybrid/ for the original failure, intermediate run, matching hashes and two-fix diff.
""")
assert v['rtl']==bench.rtl_hashes(out/'rtl')
shutil.copy2(source/'verification.json',out/'verification.tmp')
(out/'verification.tmp').rename(out/'verification.json')
print('Released verified reference to', out)
