"""Diagnostic synthesis/checkpoint queries; no production RTL or API calls."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
from datetime import datetime, timezone

ROOT = Path('/mnt/storage/alex/ppa-guidance-study-20261201/ffn-hybrid-analysis-20261209')
TRIALS = ROOT.parent / 'accum-readout-refinement-20261208'
CASES = ('ram-base', 'ram-no-dsp', 'ram-keep-output', 'ram-trim-index', 'ffn-synth', 'hybrid-placed',
         'ram-canonical', 'ram-local-word', 'ram-memory-boundary')

BANK = '''module diagnostic_bank #(parameter int W=128, D=128, A=8)(
 input logic clk,we,re,input logic[A-1:0]wa,ra,input logic[W-1:0]di,output logic[W-1:0]q);
 (* ram_style="block" *) logic[W-1:0]mem[0:D-1];
 always_ff @(posedge clk) begin
  if(we)mem[wa]<=di;
  if(re)q<=mem[ra];
 end
endmodule
'''

def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def save(p, value):
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(value, indent=2) + '\n')

def prepare(selected=None):
    ROOT.mkdir(exist_ok=True)
    for case in ((selected,) if selected else CASES):
        p = ROOT / case
        if p.exists(): raise RuntimeError('Do not overwrite diagnostic inputs')
        p.mkdir()
        (p / 'rtl').mkdir()
        if case.startswith('ram-'):
            source = TRIALS / 'runs/b0002-10-hybrid/r4/rtl'
            for name in ('gemv_engine.sv', 'gemv_reduce8.sv'): shutil.copy2(source / name, p / 'rtl' / name)
            f = p / 'rtl/gemv_engine.sv'
            text = f.read_text()
            if case == 'ram-keep-output':
                text = text.replace('    logic [WORD_W-1:0] x_rd_word;', '    (* keep = "true" *) logic [WORD_W-1:0] x_rd_word;')
                text = text.replace('    logic [WORD_W-1:0] w_rd_word', '    (* keep = "true" *) logic [WORD_W-1:0] w_rd_word')
            if case == 'ram-trim-index':
                for memory in ('x_mem', 'w_mem'):
                    for index in ('load_addr_step', 'rd_addr_step'):
                        text = text.replace(f'{memory}[{index}]', f'{memory}[{index}[$clog2(K_GROUPS)-1:0]]')
            if case == 'ram-local-word':
                text = text.replace('            logic signed [31:0] p0',
                    '            logic [WORD_W-1:0] local_word;\n            assign w_rd_word[r]=local_word;\n            logic signed [31:0] p0', 1)
                text = text.replace('w_rd_word[r] <= w_mem[rd_addr_step];', 'local_word <= w_mem[rd_addr_step];')
            if case == 'ram-memory-boundary':
                first = text.index('    (* ram_style = "block" *) logic [WORD_W-1:0] x_mem')
                last = text.index('\n    genvar r;', first)
                text = text[:first] + '''    (* keep_hierarchy="yes" *) diagnostic_bank #(.W(WORD_W),.D(K_GROUPS),.A(ADDR_W)) x_bank(
 .clk(clk),.we(load_valid && load_operand_sel && (load_addr_step<K_GROUPS)),
 .re(compute_rd_en && (rd_addr_step<K_GROUPS)),.wa(load_addr_step),.ra(rd_addr_step),
 .di(load_data_word[WORD_W-1:0]),.q(x_rd_word));
''' + text[last:]
                first = text.index('            (* ram_style = "block" *) logic [WORD_W-1:0] w_mem')
                last = text.index('\n            logic signed [31:0] p0', first)
                text = text[:first] + '''            (* keep_hierarchy="yes" *) diagnostic_bank #(.W(WORD_W),.D(K_GROUPS),.A(ADDR_W)) w_bank(
 .clk(clk),.we(load_valid && !load_operand_sel && (load_row_idx==r[ROW_W-1:0]) && (load_addr_step<K_GROUPS)),
 .re(compute_rd_en && (rd_addr_step<K_GROUPS)),.wa(load_addr_step),.ra(rd_addr_step),
 .di(load_data_word[WORD_W-1:0]),.q(w_rd_word[r]));
''' + text[last:]
            f.write_text(text)
            if case in ('ram-memory-boundary','ram-canonical'):
                (p/'rtl/diagnostic_bank.sv').write_text(BANK)
            option = ' -max_dsp 0' if case == 'ram-no-dsp' else ''
            top = 'diagnostic_bank' if case == 'ram-canonical' else 'gemv_engine'
            generic = '' if case == 'ram-canonical' else ' -generic {GEMV_ROWS=1}'
            tcl = '\n'.join([
                'cd [file dirname [info script]]', 'set_param general.maxThreads 8',
                'create_project -in_memory -part xcu280-fsvh2892-2L-e',
                'read_verilog -sv rtl/gemv_engine.sv', 'read_verilog -sv rtl/gemv_reduce8.sv',
                *(['read_verilog -sv rtl/diagnostic_bank.sv'] if case in ('ram-memory-boundary','ram-canonical') else []),
                'synth_design -top ' + top + ' -part xcu280-fsvh2892-2L-e -mode out_of_context' + generic + option,
                'create_clock -name primary -period 4.0 [get_ports clk]',
                'report_utilization -file utilization.rpt', 'report_utilization -hierarchical -file hierarchy.rpt',
                'report_high_fanout_nets -max_nets 30 -file fanout.rpt',
                'write_checkpoint -force diagnostic.dcp',
            ]) + '\n'
            scope = ('SYNTHESIS_ONLY, standalone 128x128-bit RAM, no routing or PPA acceptance'
                     if case == 'ram-canonical' else
                     'SYNTHESIS_ONLY, one GEMV row, full K=1024, no routing or PPA acceptance')
        elif case == 'ffn-synth':
            source = TRIALS / 'runs/b0001-03-gated-ffn/r1/physical'
            for f in (source / 'rtl').glob('*.sv'): shutil.copy2(f, p / 'rtl' / f.name)
            tcl = (source / 'run.tcl').read_text().split('\nopt_design\n')[0] + '\n'
            tcl += '\n'.join(['report_utilization -hierarchical -file hierarchy.rpt',
                'report_high_fanout_nets -max_nets 50 -file fanout.rpt',
                'write_checkpoint -force diagnostic.dcp',
                'set f [open mux-cells.tsv w]',
                'puts $f "cell\\tref_name"',
                'foreach c [get_cells -hier -filter {REF_NAME == MUXF8}] {puts $f "$c\\t[get_property REF_NAME $c]"}',
                'close $f']) + '\n'
            scope = 'SYNTHESIS_ONLY, exact failed FFN sources and original synthesis prefix, no placement'
        else:
            scope = 'READ_ONLY query of saved hybrid post-placement checkpoint'
            tcl = 'cd [file dirname [info script]]\nset_param general.maxThreads 8\n'
            tcl += f'open_checkpoint {{{TRIALS}/runs/b0002-10-hybrid/r4/physical/pre_route.dcp}}\n'
            tcl += r'''
report_design_analysis -congestion -file congestion.rpt
report_utilization -hierarchical -file hierarchy.rpt
report_high_fanout_nets -max_nets 100 -file fanout.rpt
set f [open cells.tsv w]
puts $f "cell\tref_name\tsite\tslr"
foreach c [get_cells -hier -filter {IS_PRIMITIVE}] {
    set ref [get_property REF_NAME $c]
    if {![regexp {^(FD|DSP|RAM|SRL|MUXF)} $ref]} {continue}
    puts $f "$c\t$ref\t[get_sites -quiet -of_objects $c]\t[get_slrs -quiet -of_objects $c]"
}
close $f
set f [open huge-nets.tsv w]
puts $f "net\tpin\tref_pin\tcell\tref_name\tsite\tslr"
foreach name {{load_cmd_payload[12]} {load_cmd_payload[17]} rst} {
    set n [get_nets -quiet $name]
    foreach pin [get_pins -quiet -of_objects $n] {
        set c [get_cells -quiet -of_objects $pin]
        puts $f "$name\t$pin\t[get_property REF_PIN_NAME $pin]\t$c\t[get_property REF_NAME $c]\t[get_sites -quiet -of_objects $c]\t[get_slrs -quiet -of_objects $c]"
    }
}
close $f
set f [open lutram-examples.txt w]
foreach c [lrange [get_cells -hier -filter {REF_NAME =~ RAM* && REF_NAME !~ RAMB*}] 0 3] {
    puts $f "CELL $c REF [get_property REF_NAME $c]"
    foreach pin [get_pins -of_objects $c] {puts $f "$pin : [get_nets -quiet -of_objects $pin]"}
}
close $f
'''
        (p / 'run.tcl').write_text(tcl)
        save(p / 'manifest.json', {'case':case,'scope':scope,
             'source_sha256':{str(f.relative_to(p)):sha(f) for f in sorted(p.rglob('*')) if f.is_file()},
             'note':'Diagnostic results do not replace the failed implementation records'})
    print(json.dumps({'prepared':[selected] if selected else list(CASES),'root':str(ROOT)}))

def run(case):
    os.environ['NPU_TOOL_QUEUE_EDA_SLOTS'] = '2'
    sys.path.insert(0, str(TRIALS / 'runtime'))
    from multigent.tools.process import run_process
    p = ROOT / case
    manifest = json.loads((p / 'manifest.json').read_text())
    assert all(sha(p / name) == h for name,h in manifest['source_sha256'].items())
    if (p / 'vivado.log').exists(): raise RuntimeError('Do not rerun in a used directory')
    start = datetime.now(timezone.utc).isoformat()
    result = run_process(['/tools/Xilinx/Vivado/2023.2/bin/vivado','-mode','batch','-source','run.tcl','-notrace'],
        cwd=p, text=True,capture_output=True,timeout=3600,resource='vivado',queue_status_path=p / 'queue.json')
    (p / 'stdout.log').write_text(result.stdout)
    (p / 'stderr.log').write_text(result.stderr)
    save(p / 'completion.json', {'return_code':result.returncode,'started_at':start,
         'finished_at':datetime.now(timezone.utc).isoformat(),'scope':manifest['scope']})
    print(json.dumps({'case':case,'return_code':result.returncode}))

if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('action',choices=('prepare','run'))
    a.add_argument('--case',choices=CASES)
    args = a.parse_args()
    if args.action == 'prepare': prepare(args.case)
    else: run(args.case)
