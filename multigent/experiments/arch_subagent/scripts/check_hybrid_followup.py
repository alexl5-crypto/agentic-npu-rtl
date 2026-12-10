"""Focused native checks, not a full accelerator arithmetic regression."""
from __future__ import annotations
import argparse
import json
from pathlib import Path
import shutil

import hybrid_physical_followup as trial
import readout_refinement as base


def prepare(attempt):
    root = trial.ROOT / 'runs' / trial.CASE / attempt
    parent = root.parent / 'inputs/parent-rtl'
    checks = root / 'checks'
    checks.mkdir(exist_ok=True)
    old_gemm = (parent / 'gemm_engine.sv').read_text()
    new_gemm = (root / 'rtl/gemm_engine.sv').read_text()
    assert old_gemm.split('wire compute_rd_en', 1)[1].split('integer rv;', 1)[0] == new_gemm.split('wire compute_rd_en', 1)[1].split('integer rv;', 1)[0]
    for name in ('gemm_pe.sv', 'gemv_reduce8.sv', 'b0002_10_hybrid_top.sv'):
        assert (parent / name).read_bytes() == (root / 'rtl' / name).read_bytes(), name
    prefix = new_gemm.split('wire compute_rd_en', 1)[0]
    prefix = prefix.replace('module gemm_engine', 'module gemm_readout_projection', 1)
    prefix = prefix.replace('output logic error_sticky\n', 'output logic error_sticky,\n    input logic [GEMM_ROWS*GEMM_COLS*48-1:0] test_acc\n', 1)
    binding = '''    genvar mr,mc;
    generate for(mr=0;mr<GEMM_ROWS;mr++)begin:M_R
      for(mc=0;mc<GEMM_COLS;mc++)begin:M_C
        assign pe_accum[mr][mc]=test_acc[(mr*GEMM_COLS+mc)*48+:48];
      end
    end endgenerate
'''
    projection = prefix + binding + '    integer rv;' + new_gemm.split('integer rv;', 1)[1]
    (checks / 'gemm_projection.sv').write_text(projection)
    old_checks = trial.PARENT.parent / 'r3/checks'
    shutil.copy2(old_checks / 'gemv_projection.sv', checks / 'gemv_projection.sv')
    tb = (old_checks / 'tb.sv').read_text()
    # Exactly ten GEMM edge intervals; unchanged GEMV six edge intervals.
    tb = tb.replace('[0:8]', '[0:10]').replace('i<9', 'i<11').replace('i=8;', 'i=10;').replace('em[8]', 'em[10]').replace('dm[8]', 'dm[10]')
    (checks / 'trees_tb.sv').write_text(tb)
    original = (parent / 'gemv_engine.sv').read_text().replace('module gemv_engine', 'module parent_gemv_engine', 1)
    (checks / 'parent_gemv_engine.sv').write_text(original)
    (checks / 'gemv_tb.sv').write_text(GEMV_TB)
    base.save(checks / 'inputs.json', {'candidate_rtl': base.hashes(root / 'rtl'),
        'test_sources': {p.name: base.sha(p) for p in checks.glob('*.sv')},
        'protected_sources_match': True,
        'scope': 'Exact candidate GEMM readout projection plus actual five-row full-K GEMV differential test; not full arithmetic regression'})
    return root


GEMV_TB = '''module tb;
 timeunit 1ns;timeprecision 1ps;
 logic clk=0;always #5 clk=~clk;
 logic rst=1,lv=0,op=0,start=0,req=0;logic[2:0]row=0,rr=0;
 logic[7:0]addr=0;logic[511:0]data=0;
 wire signed[47:0]od,nd;wire ov,nv,ob,nb,ofin,nfin,oe,ne;
 parent_gemv_engine #(.GEMV_ROWS(5)) old_dut(.clk(clk),.rst(rst),.load_valid(lv),.load_operand_sel(op),.load_row_idx(row),.load_addr_step(addr),.load_data_word(data),.start_pulse(start),.clear_accum(1'b1),.read_req_valid(req),.read_row_idx(rr),.read_data_s48(od),.read_data_valid(ov),.busy(ob),.done_pulse(ofin),.error_sticky(oe));
 gemv_engine #(.GEMV_ROWS(5)) new_dut(.clk(clk),.rst(rst),.load_valid(lv),.load_operand_sel(op),.load_row_idx(row),.load_addr_step(addr),.load_data_word(data),.start_pulse(start),.clear_accum(1'b1),.read_req_valid(req),.read_row_idx(rr),.read_data_s48(nd),.read_data_valid(nv),.busy(nb),.done_pulse(nfin),.error_sticky(ne));
 logic we=0,re=0;logic[7:0]wa=0,ra=0;logic[127:0]di=0;wire[127:0]q;
 gemv_operand_bank bank(.clk(clk),.we(we),.re(re),.wa(wa),.ra(ra),.di(di),.q(q));
 logic[127:0]model[0:127],expected_q;bit q_known=0;
 int compared=0,done_count=0;
 initial begin
  for(int n=0;n<5000;n++)begin
   int j,k;
   @(negedge clk);j=n%2000;rst=(j<3);lv=0;start=(j==1000||j==1400);
   req=(j%7!=0);rr=3'(j%5);
   if(j>=3&&j<771)begin
    k=j-3;lv=1;op=(k<128);row=3'(k/128-1);addr=8'(k%128);
   end else if(j>=780&&j<800)begin lv=1;op=j%2;row=3'(j%5);addr=8'd200;end
   for(int lane=0;lane<32;lane++)data[lane*16+:16]=16'(n*13+lane*977-15000);
   if(n<128)begin we=1;wa=8'(n);re=0;end
   else begin we=(n%3!=0);re=(n%4!=0);wa=8'((n*19)%128);ra=(n%11==0)?wa:8'((n*7)%128);end
   for(int lane=0;lane<8;lane++)di[lane*16+:16]=16'(n*997+lane*233);
   if(re)begin expected_q=model[ra];q_known=1;end
   if(we)model[wa]=di;
   @(posedge clk);#1;
   if({ob,ofin,oe,ov}!=={nb,nfin,ne,nv})$fatal(1,"GEMV control mismatch n=%0d",n);
   if(ov)begin if(od!==nd)$fatal(1,"GEMV data mismatch n=%0d",n);compared++;end
   if(ofin)done_count++;
   if(q_known&&q!==expected_q)$fatal(1,"bank read/hold/collision mismatch n=%0d",n);
  end
  if(compared<1000||done_count<4)$fatal(1,"insufficient exercised reads/jobs");
  $display("GEMV_MEMORY_PASS results=%0d completed_jobs=%0d fullK=1024 rows=5 enabled reads/writes, reloads, reset, bank collisions and output hold",compared,done_count);$finish;
 end
endmodule
'''


def run(attempt, which):
    root = trial.ROOT / 'runs' / trial.CASE / attempt
    base.ROOT = trial.ROOT
    base.configure(root)
    from multigent.tools.process import run_process
    c = root / 'checks' / which
    c.mkdir(exist_ok=True)
    sources = ([root/'checks/trees_tb.sv', root/'checks/gemm_projection.sv', root/'checks/gemv_projection.sv']
               if which == 'trees' else [root/'checks/gemv_tb.sv',root/'checks/parent_gemv_engine.sv',
                   root/'rtl/gemv_engine.sv',root/'rtl/gemv_operand_bank.sv',root/'rtl/gemv_reduce8.sv'])
    cmd = ['verilator','--binary','--timing','--sv','-Wno-fatal','-CFLAGS','-std=c++20',
           '--top-module','tb','--Mdir',str(c/'obj'),'--build-jobs','8',*[str(p) for p in sources]]
    build = run_process(cmd,cwd=c,text=True,capture_output=True,timeout=600,
                        resource='simulation',queue_status_path=c/'compile-queue.json')
    (c/'compile.log').write_text(build.stdout+'\n'+build.stderr)
    if build.returncode:
        raise RuntimeError('Compile failed: '+str(c/'compile.log'))
    sim = run_process([str(c/'obj/Vtb')],cwd=c,text=True,capture_output=True,timeout=600,
                      resource='simulation',queue_status_path=c/'run-queue.json')
    (c/'simulation.log').write_text(sim.stdout+'\n'+sim.stderr)
    base.save(c/'result.json',{'status':'PASS' if sim.returncode==0 else 'FAIL',
        'candidate_sha256':base.hashes(root/'rtl'), 'test_inputs_sha256':base.sha(root/'checks/inputs.json'),
        'compile_log_sha256':base.sha(c/'compile.log'), 'simulation_log_sha256':base.sha(c/'simulation.log')})
    print(sim.stdout[-1200:])
    if sim.returncode:
        raise RuntimeError('Simulation failed')


if __name__ == '__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('action',choices=('prepare','trees','gemv'))
    p.add_argument('--attempt',default='r1')
    args=p.parse_args()
    if args.action=='prepare': prepare(args.attempt)
    else: run(args.attempt,args.action)
