from pathlib import Path
import shutil, json
from multigent.comp_pipe import bench
from multigent.comp_pipe.study import save
from concurrent.futures import ThreadPoolExecutor
import sys
base=Path(__file__).resolve().parents[1]
lib=bench.LIB
# Generate a reusable unstalled dot core from the measured second-cohort tree.
rtl=(lib/'rtl/cp_p2_dot_tree.sv').read_text()
arithmetic=rtl[rtl.index('    // Clock every data'):rtl.index('    logic [STAGES-1:0]')]
arithmetic=arithmetic.replace('REGISTER_LINKS && l < LEVELS','l <= LINKS')
core='''// Registered input, DSP product, product output and exact balanced add tree.
// Caller supplies admission and keeps metadata aligned for 3+clog2(LANES)+LINKS edges.
module cp_p4_dot_core #(
    parameter int LANES=96, LINKS=6, ELEM_W=16
) (
    input logic clk,
    input logic [LANES*ELEM_W-1:0] a_flat,b_flat,
    output logic signed [47:0] result
);
    localparam int LEVELS=$clog2(LANES), PROD_W=2*ELEM_W;
    if (LANES<1 || LINKS<0 || LINKS>LEVELS || PROD_W+LEVELS>48)
        initial $fatal(1,"dot tree shape");
'''+arithmetic+'''
    assign result=48'($signed(g_level[LEVELS].word[0]));
endmodule
'''
(lib/'rtl/cp_p4_dot_core.sv').write_text(core)
def verify(case,n,h,t):
    w=base/'runs'/case/'lego-r01'
    (w/'rtl').mkdir(parents=True)
    ctrl=base/'controls'/case
    header=(ctrl/'rtl/compute_top.sv').read_text().split(');',1)[0]+');\n'
    links=6 if h>1 else (5 if n==64 else 4)
    stages=3+(n-1).bit_length()+links
    handshake=h==1
    fire='in_valid && in_ready' if handshake else 'in_valid'
    body=f'''
    localparam int STAGES={stages};
    logic [STAGES-1:0] valid;
    logic [{t-1}:0] tag [STAGES];
    always_ff @(posedge clk) begin
        if(rst) valid<='0;
        else valid<={{valid[STAGES-2:0],{fire}}};
        tag[0]<=in_tag;
        for(int k=1;k<STAGES;k++) tag[k]<=tag[k-1];
    end
'''
    components=['cp_p4_dot_core']
    if handshake:
        body+=f'''
    wire signed [47:0] sum;
    cp_p4_dot_core #(.LANES({n}),.LINKS({links})) pipe(.clk,.a_flat,.b_flat,.result(sum));
    cp_credit_sink #(.DATA_W({t+48}),.DEPTH(16)) sink (
        .clk,.rst,.reserve_valid(in_valid),.reserve_ready(in_ready),
        .result_valid(valid[STAGES-1]),.result_data({{tag[STAGES-1],sum}}),
        .out_valid,.out_ready,.out_data({{out_tag,out_sum}}));
'''
        components+=['cp_credit_sink']
        tb='tb_p4_dot'+str(n)
        sv=(lib/'tests/tb_p2_dot64_500.sv').read_text().replace('tb_p2_dot64_500',tb)
        sv=sv.replace('1023:0',str(16*n-1)+':0').replace('[15:0] in_tag',f'[{t-1}:0] in_tag').replace('[15:0] tag',f'[{t-1}:0] tag').replace("in_tag=16'","in_tag="+str(t)+"'").replace('[63:0] held',f'[{t+47}:0] held')
        sv=sv.replace('<64;',f'<{n};').replace('id<68',f'id<{n+4}').replace('dot64 checked',f'dot{n} checked')
        sv=sv.replace('cycle-item.arrival > 16','cycle-item.arrival != 15')
        advice=f'Preserve fully stallable tag and score. Reserve a slot on admission. Register operands and both DSP stages, then grow the sum by one bit per registered level. Use {links} extra intermediate links to hold full-rate latency to 15 edges with 16 reservations. Never stall multipliers from downstream. Check the original clock and resource ceilings.'
    else:
        body+=f'''
    for(genvar j=0;j<{h};j++) begin : head
        (* keep_hierarchy="yes" *) cp_p4_dot_core #(.LANES({n}),.LINKS({links})) pipe (
            .clk,.a_flat(q_flat),.b_flat(keys_flat[j*{16*n}+:{16*n}]),
            .result(out_sums[j*48+:48]));
    end
    assign out_tag=tag[STAGES-1];
    assign out_valid=valid[STAGES-1] && !rst;
'''
        tb='tb_p4_fixed'+str(n)
        sv=(base/'drivers/fixed.sv').read_text().replace('TB_TOP',tb).replace('N_FEATURES',str(n)).replace('N_HEADS',str(h))
        advice=f'One atomic transaction launches {h} concurrent signed dot trees of {n} lanes. Keep one input register per head and the signed DSP product and result registers. Use 7 registered add levels with 6 inter-level links, propagate tags and valid on every clock. The valid-only consumer requires no credit circuit. Suppress ownership on reset and preserve every input at II=1 and a latency of 16.'
    (lib/'tests'/f'{tb}.sv').write_text(sv)
    for comp in components:shutil.copy2(lib/f'rtl/{comp}.sv',w/'rtl')
    (w/'rtl/compute_top.sv').write_text(header+body+'endmodule\n')
    (w/'guide.txt').write_text(advice+'\n')
    save(w/'experiment.json',dict(case=case,arm=w.name,components=components,testbench=tb,placement='automatic',scope='U280 OOC, independent full-size top-level simulation',author='Local Codex',latency=stages+int(handshake)))
    bench.check_simulation(w)
    print(case,(w/'functional/run.log').read_text().splitlines()[0],flush=True)
if __name__=='__main__':
    jobs=[('toy1-d01-dot64',64,1,12),('h06-dot128-500mhz',128,1,16),('c02-upfront-bundle',96,4,16),('c04-upfront-pipeline',80,2,16),('c05-upfront-conv',112,4,16)]
    with ThreadPoolExecutor(max_workers=2) as pool:
        futures=[pool.submit(verify,*j) for j in jobs]
        for f in futures:f.result()
