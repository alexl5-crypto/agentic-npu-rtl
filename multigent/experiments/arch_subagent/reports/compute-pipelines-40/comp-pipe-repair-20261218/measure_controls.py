"""Independent checks on archived RTL plus an isolated read-valid correction."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import shutil, traceback
from multigent.comp_pipe.repair import bench, save, implement
base=Path(__file__).resolve().parent
def measure(name):
    trellis=name in ('r0','r1')
    case='n12-08-trellis-acs64' if trellis else 'b0001-04-stereo'
    w=base/'control-checks'/case/name
    w.mkdir(parents=True)
    try:
        folder=base/'analysis'/('trellis' if trellis else 'stereo-control-check')/name
        (w/'rtl').mkdir()
        for p in folder.glob('*.sv'): shutil.copy2(p,w/'rtl'/p.name)
        shutil.copy2(base/'controls'/case/'request.md',w/'request.md')
        top='tb_p3_trellis' if trellis else 'tb_stereo2cycle_control'
        save(w/'experiment.json',dict(case=case,arm=name,testbench=top,components=[],
             author='Archived no-block control' if trellis else 'No-block control, only BRAM read-valid corrected',
             target_to_beat_ns=.234 if trellis else .022))
        bench.check_simulation(w)
        print(name,(w/'functional/run.log').read_text().splitlines()[0],flush=True)
        if not trellis:
            assert 'RESULT matches=12 mismatches=0' in (folder.parent/'run-delayed.log').read_text()
            implement(base,w)
    except Exception:
        (w/'driver-error.log').write_text(traceback.format_exc())
        traceback.print_exc()
        raise
if __name__=='__main__':
    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(measure,['delayed','r1','r0']))
