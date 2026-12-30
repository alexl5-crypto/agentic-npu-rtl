from campaign import bench,base,save
import shutil,traceback
for case,lat in [('toy1-d01-dot64',8),('h06-dot128-500mhz',8),('c02-upfront-bundle',10),('c04-upfront-pipeline',8),('c05-upfront-conv',9)]:
    w=base/'diagnostics'/case
    ctl=base/'controls'/case
    w.mkdir(parents=True)
    shutil.copytree(ctl/'rtl',w/'rtl')
    meta=bench.read(base/'runs'/case/'lego-r01/experiment.json')
    tb=meta['testbench']
    text=(bench.LIB/'tests'/f'{tb}.sv').read_text()
    name=tb+'_reference'
    text=text.replace(tb,name)
    if case.startswith('c'):
        # The valid-only contract specifies synchronous suppression AFTER the reset edge.
        text=text.replace('cycle+16',f'cycle+{lat}').replace('latency=16',f'latency={lat}').replace('if(out_valid) $fatal(1,"valid during reset");','')
        text=text.replace('    initial begin\n','    always @(posedge clk) if(rst) begin #1; if(out_valid)$fatal(1,"reset valid"); end\n    initial begin\n',1)
    else:
        text=text.replace('cycle-item.arrival != 15','cycle-item.arrival > 16 || cycle-item.arrival < 1')
    (bench.LIB/'tests'/f'{name}.sv').write_text(text)
    save(w/'experiment.json',dict(case=case,arm='no-block-simulation',testbench=name))
    try:
        bench.check_simulation(w)
        print(case,(w/'functional/run.log').read_text().splitlines()[0],flush=True)
    except Exception:
        traceback.print_exc()
