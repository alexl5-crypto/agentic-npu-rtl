from multigent.comp_pipe import bench
from multigent.comp_pipe.study import save
from inventory import base
import shutil
case='c03-upfront-lookup'
w=base/'runs'/case/'lego-r01'
(w/'rtl').mkdir(parents=True)
h=(base/'controls'/case/'rtl/compute_top.sv').read_text().split(');',1)[0]
(w/'rtl/compute_top.sv').write_text(h+');\n    cp_p4_feature_lookup lookup (.*);\nendmodule\n')
modules=['cp_credit_sink','cp_p4_feature_lookup']
for name in modules:shutil.copy2(bench.LIB/f'rtl/{name}.sv',w/'rtl')
(w/'guide.txt').write_text('Retain all 16384 x 128 bits in sixteen separate 1024x128 synchronous BRAM banks. Delay write data and bank strobe together, never drop a prior accepted load on reset. Align valid and tag with a registered 4-by-4 return mux and pre-reserve one of sixteen slots. Check stalled output, load priority, collision ordering, saturation of reservations and every location after a reset.')
save(w/'experiment.json',dict(case=case,arm=w.name,components=modules,testbench='tb_p4_feature_lookup',placement='automatic',scope='U280 OOC, exhaustive address scan and randomized data',author='Local Codex',latency=7))
bench.check_simulation(w)
print((w/'functional/run.log').read_text())
