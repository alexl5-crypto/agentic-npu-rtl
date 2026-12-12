"""Read-only physical audit and a focused native RLE diagnostic; no model calls."""
from pathlib import Path
import argparse
import difflib
import hashlib
import json
import os
import re
import sys

RECOVERY = Path('/mnt/storage/alex/ppa-guidance-study-20261201/novel-metadata-recovery-20261210')
LAB = RECOVERY.parent / 'optimizer-regression-audit-20261212'
CASES = {
    'image-window3x3': ('meta-r1-n12-02-image-window3x3', 'av1-r0-p0-v0-attempt5', 'av1-r0-p1-v0-attempt10'),
    'compact32': ('meta-r1-n12-04-compact32', 'av1-r0-p0-v0-attempt5', 'av1-r0-p1-v0-attempt10'),
    'byte-rle8': ('meta-r1-n12-10-byte-rle8', 'av2-r0-p0-v0-attempt7', 'av2-r0-p1-v0-attempt12'),
}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def save(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=2) + '\n')


def collect():
    result = {}
    for name, (run, before, after) in CASES.items():
        root = RECOVERY / 'runs' / run
        dest = LAB / name
        dest.mkdir(parents=True, exist_ok=True)
        plan = json.loads((root / 'optimization/plan-p0.json').read_text())
        save(dest / 'optimizer-plan.json', plan)
        versions = {}
        sources = {}
        for label, bundle in [('baseline', before), ('round_one', after)]:
            p = root / 'synthesis' / bundle
            native = json.loads((p / 'result.json').read_text())
            paths = []
            for block in re.split(r'(?=Slack \()', (p / 'critical_paths.rpt').read_text())[1:]:
                def grab(pattern):
                    m = re.search(pattern, block)
                    return m.group(1).strip() if m else None
                paths.append({
                    'source': grab(r'\n  Source:\s+([^\n]+)'),
                    'destination': grab(r'\n  Destination:\s+([^\n]+)'),
                    'slack': grab(r'Slack \([^)]*\)\s*:\s*([^\n]+)'),
                    'data_path': grab(r'Data Path Delay:\s*([^\n]+)'),
                    'logic_levels': grab(r'Logic Levels:\s*([^\n]+)'),
                })
            sources[label] = {x.name: x for x in (p / 'rtl').glob('*.sv')}
            (dest / label / 'rtl').mkdir(parents=True, exist_ok=True)
            for filename, source in sources[label].items():
                (dest / label / 'rtl' / filename).write_bytes(source.read_bytes())
            versions[label] = {
                'bundle': str(p), 'manifest_sha256': native['manifest_sha256'],
                'metrics': native['metrics'], 'critical_paths': paths,
                'constraints_sha256': sha(p / 'constraints.xdc'),
                'source_sha256': {n: sha(x) for n, x in sources[label].items()},
            }
            for f in ['critical_paths.rpt', 'timing_summary.rpt', 'constraints.xdc']:
                (dest / f'{label}-{f}').write_bytes((p / f).read_bytes())
        assert plan['evidence_manifest_sha256'] == versions['baseline']['manifest_sha256']
        assert versions['baseline']['constraints_sha256'] == versions['round_one']['constraints_sha256']
        diffs = []
        for filename in sorted(sources['baseline']):
            a, b = sources['baseline'][filename], sources['round_one'][filename]
            diffs.extend(difflib.unified_diff(a.read_text().splitlines(True), b.read_text().splitlines(True),
                         fromfile=f'baseline/{filename}', tofile=f'round_one/{filename}'))
        (dest / 'rtl.diff').write_text(''.join(diffs))
        provenance = {}
        for agent, pattern in [('optimizer', 'ppa-optimizer-*-p0.json'), ('generator', 'rtl-generator-*-p1-semantic0.json')]:
            trace = next((root / 'logs/agent_traces').glob(pattern))
            obj = json.loads(trace.read_text())
            attempt = obj['attempts'][-1]
            output = json.loads(attempt['output_text'])
            provenance[agent] = {'trace': str(trace), 'trace_sha256': sha(trace),
                'model_requested': obj['model_requested'], 'model_returned': attempt['model_returned'],
                'self_report': {k: output[k] for k in ['summary', 'known_risks', 'contract_checks'] if k in output}}
        inspections = {p.name: json.loads(p.read_text())['status'] for p in sorted((root / 'patchup').glob('inspection-*.json'))}
        arch = json.loads((root / 'architecture/architect_result.json').read_text())['architecture_contract']
        result[name] = {'run': run, 'plan': plan, 'versions': versions, 'agent_provenance': provenance,
            'accumulator_inspections': inspections, 'frozen_latency_model': arch.get('latency_model'),
            'frozen_pipeline': arch.get('pipeline'), 'run_config': json.loads((root / 'run-config.json').read_text())}
    save(LAB / 'evidence.json', result)
    print(json.dumps({n: {v: d['metrics']['wns_ns'] for v, d in x['versions'].items()} for n, x in result.items()}))


TB = '''module tb;
 timeunit 1ns; timeprecision 1ps;
 logic clk=0; always #5 clk=~clk;
 logic rst=1; logic [1:0] iv=0; wire [1:0] ir,ov,ol;
 logic[63:0] data; logic[3:0] count; logic last=1;
 wire[127:0] pairs[2]; wire[3:0] oc[2]; wire[15:0] ot[2];
 old_core a(.clk(clk),.rst(rst),.in_valid(iv[0]),.in_ready(ir[0]),.in_data(data),.in_count(count),.in_last(last),.in_tag(16'h1234),.out_valid(ov[0]),.out_ready(1'b1),.out_pairs(pairs[0]),.out_count(oc[0]),.out_last(ol[0]),.out_tag(ot[0]));
 new_core b(.clk(clk),.rst(rst),.in_valid(iv[1]),.in_ready(ir[1]),.in_data(data),.in_count(count),.in_last(last),.in_tag(16'h1234),.out_valid(ov[1]),.out_ready(1'b1),.out_pairs(pairs[1]),.out_count(oc[1]),.out_last(ol[1]),.out_tag(ot[1]));
 int accepted[2],outputs[2],errors[2]; logic[127:0] expected; int expected_count;
 initial begin
  data=0; count=0;
  for(int scenario=0;scenario<3;scenario++)begin
   @(negedge clk); rst=1;iv=0;
   repeat(3)@(negedge clk);
   for(int k=0;k<2;k++)begin accepted[k]=0;outputs[k]=0;errors[k]=0;end
   if(scenario==0)begin data=64'h41;count=1;expected=128'h4101;expected_count=1;end
   if(scenario==1)begin data=64'h4141414141414141;count=8;expected=128'h4108;expected_count=1;end
   if(scenario==2)begin data=64'h4847464544434241;count=8;expected=128'h48014701460145014401430142014101;expected_count=8;end
   rst=0; iv=3;
   for(int cycle=0;cycle<72;cycle++)begin
    @(posedge clk);
    for(int k=0;k<2;k++)begin
     if(iv[k]&&ir[k])accepted[k]++;
     if(ov[k])begin
      outputs[k]++;
      if(pairs[k]!==expected||oc[k]!==4'(expected_count)||ol[k]!==1'b1||ot[k]!==16'h1234)errors[k]++;
      $display("OUTPUT scenario=%0d version=%0d cycle=%0d count=%0d last=%0d pairs=%032h",scenario,k,cycle,oc[k],ol[k],pairs[k]);
     end
    end
    @(negedge clk);
    for(int k=0;k<2;k++)iv[k]=(accepted[k]==0);
   end
   for(int k=0;k<2;k++)$display("RESULT scenario=%0d version=%0d accepted=%0d outputs=%0d wrong_outputs=%0d",scenario,k,accepted[k],outputs[k],errors[k]);
  end
  $finish;
 end
endmodule
'''


def simulate():
    import verilator
    vroot = Path(verilator.__file__).resolve().parent
    os.environ['VERILATOR_ROOT'] = str(vroot)
    os.environ['PATH'] = os.pathsep.join([str(vroot / 'bin'), str(Path(sys.executable).parent), os.environ.get('PATH', '')])
    os.environ['MAKEFLAGS'] = '-j8 CXX=g++ LINK=g++ AR=ar CFG_CXXFLAGS_PCH_I=-include'
    os.environ['NPU_TOOL_QUEUE_SIMULATION_SLOTS'] = '2'
    sys.path.insert(0, str(RECOVERY / 'runtime'))
    from multigent.tools.process import run_process
    root = LAB / 'rle-directed-check'
    root.mkdir(parents=True, exist_ok=True)
    run, before, after = CASES['byte-rle8']
    inputs = {}
    for bundle, name in [(before, 'old_core'), (after, 'new_core')]:
        p = RECOVERY / 'runs' / run / 'synthesis' / bundle / 'rtl/rle8_core.sv'
        (root / f'{name}.sv').write_text(p.read_text().replace('module rle8_core', f'module {name}', 1))
        inputs[name] = {'source': str(p), 'sha256': sha(p), 'only_edit': 'module identifier renamed for side-by-side test'}
    (root / 'tb.sv').write_text(TB)
    command = ['verilator', '--binary', '--timing', '--sv', '-Wno-fatal', '-CFLAGS', '-std=c++20',
               '--top-module', 'tb', '--Mdir', str(root / 'obj'), '--build-jobs', '8',
               *[str(root / f) for f in ['tb.sv', 'old_core.sv', 'new_core.sv']]]
    build = run_process(command, cwd=root, text=True, capture_output=True, timeout=600,
                        resource='simulation', queue_status_path=root / 'compile-queue.json')
    (root / 'compile.log').write_text(build.stdout + '\n' + build.stderr)
    if build.returncode:
        raise RuntimeError(f'Compilation failed: {root}/compile.log')
    sim = run_process([str(root / 'obj/Vtb')], cwd=root, text=True, capture_output=True, timeout=120,
                      resource='simulation', queue_status_path=root / 'run-queue.json')
    (root / 'simulation.log').write_text(sim.stdout + '\n' + sim.stderr)
    results = []
    for values in re.findall(r'RESULT scenario=(\d+) version=(\d+) accepted=(\d+) outputs=(\d+) wrong_outputs=(\d+)', sim.stdout):
        results.append(dict(zip(['scenario', 'version', 'accepted', 'outputs', 'wrong_outputs'], map(int, values))))
    save(root / 'result.json', {'scope': 'Three legal single-beat packets; ready sink; 72-clock observation; not full verification',
        'compile_returncode': build.returncode, 'simulation_returncode': sim.returncode, 'inputs': inputs,
        'testbench_sha256': sha(root / 'tb.sv'), 'results': results})
    print(sim.stdout)
    if sim.returncode or len(results) != 6:
        raise RuntimeError('Diagnostic simulation did not complete')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('action', choices=['collect', 'simulate'])
    args = p.parse_args()
    collect() if args.action == 'collect' else simulate()
