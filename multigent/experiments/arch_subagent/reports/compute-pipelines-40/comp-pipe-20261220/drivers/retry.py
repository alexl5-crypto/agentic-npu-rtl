"""Apply the local timing rule only to a measured, verified parent and release after re-simulation."""
from campaign import base, bench, refs, validate, save
from multigent.comp_pipe import repair
from pathlib import Path
import sys
case,revision=sys.argv[1:]
w=base/'runs'/case
parent=w/('lego-r%02d'%int(revision))
out=w/('lego-r%02d'%(int(revision)+1))
v=validate(parent)
assert v['area_ok'] and v['metrics']['whs_ns']>=0
target=refs[case]['reference_ns']
ctrl=w/'control-fixed'
if (ctrl/'validated.json').exists() and bench.read(ctrl/'validated.json')['metrics']:
    ctl=validate(ctrl)
    if ctl['area_ok'] and ctl['metrics']['whs_ns']>=0:
        target=max(target,ctl['metrics']['wns_ns']) if case!='n12-07-histogram16x512' else ctl['metrics']['wns_ns']
key,r,sample=repair.choose(parent,target)
print(case,key,sample[0],flush=True)
out.mkdir()
repair.assemble(parent,out,target)
old=bench.read(parent/'experiment.json')
cfg=bench.read(out/'experiment.json')
for field in ['compute_cycles','read_latency_cycles','expected_dsp','scope']:
    if field in old:cfg[field]=old[field]
save(out/'experiment.json',cfg)
bench.check_simulation(out)
print((out/'functional/run.log').read_text(),flush=True)
