"""Isolated GPT-5.3 readout repair and source-bound physical replay.

This is an investigator-driven experiment, not an automatic graph hook. Generation,
independent review, and implementation are separate commands. Existing campaigns
and their budget ledgers are never resumed or modified.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys

ROOT = Path('/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-refinement-20261208')
OLD = ROOT.parent / 'accum-readout-patchup-20261203'
REPO = Path('/home/alex/arch_subagent_experiments')
TEAM = Path('/home/alex/agentic-npu-rtl-team-20261120')
CASES = ('b0001-03-gated-ffn', 'b0001-05-tracking', 'b0002-05-tracking', 'b0002-10-hybrid')

COMMON = """Implement a real distributed registered reduction of accumulator readout.
The previous advice 'pipeline the output' was insufficient. A register after a huge
mux, a whole-row snapshot, or 16/36 tile candidates meeting at one unregistered
central mux does not satisfy this repair.

Use contiguous 4x4 PE tiles as leaves. Each leaf selects at most 16 raw 48-bit
accumulators into ONE local registered word. Merge neighboring tile columns by
PAIRWISE registered selections at EVERY level, then merge neighboring tile rows
the same way. Carry odd unpaired nodes through an equal-latency register. No
registered destination may select more than two prior-stage candidate words.
The leaf is the only stage allowed to inspect raw accumulators. Use elaboration
constants/generate blocks for contiguous membership. Do not use a flattened global
dynamic accumulator index, a shared full-row payload bank, or an all-tiles final
mux. A flat WIRE port is fine if individual local leaves use only constant slices.
Keep all instantiated dimensions/compute parallelism unchanged. Extra response
cycles are explicitly authorized. Describe exact stage counts, pipeline valid and
address alignment, legal/illegal request handling, backpressure, and reset flush.
Avoid reset and global CE on temporary payload where validity already masks it.
No global ready/stall should fan out to all leaf data registers. Use one outstanding
request if already the contract, capture the selected accumulator snapshot before
any later computation can overwrite it, and hold the final response until consumed.

PROTECTED COMPUTE: preserve PE modules byte for byte. Preserve all memory arrays,
operand reads, load/start acceptance, skew/forwarding paths, reset/clear behavior,
MAC enables, run/done counters, and arithmetic. Do not fix routing by splitting the
compute arrays, duplicating full accumulator snapshots, removing reset/clear from
PE forwarding, reducing DSP count, or delaying/removing computation. Source can be
reorganized only as needed to replace readout. Existing arithmetic defects are
outside this repair. Keep module names, file mapping, all port names and widths,
and all non-readout parameter behavior. Preserve function/task names.
Emit complete changed files. Include the concrete old-to-new architecture and
latency in your structured result. FULL regression_required is a request, not a
claim tests were executed. The experiment runs static and focused readout tests.
"""

HINTS = {
    CASES[0]: """Two 32x64 K64 arrays, target 275MHz (3.636363636ns), U280.
Original result_selector.data1 selected among 2048 words. First rewrite grouped
512 words per register and failed with 158487 conflicts. A later 32-row-per-column
snapshot legally routed at WNS -0.520ns. Its worst path is PE[30][47] ->
read_row_reg[47][39], 4.106ns data delay of which 3.594ns is wiring. So routability
is demonstrated, while full-height row collection still violates timing.
Start from the ORIGINAL frozen engine/selector, not a rejected mutable candidate.
Implement the 4x4 local leaves and pairwise two-axis tree inside result_selector,
using constant slices of its existing acc_matrix_flat port. gemm_engine and top
should remain byte-identical unless a demonstrable read-valid wait adjustment is
essential. The top already waits for eng_read_valid. Keep its one-outstanding
protocol. Leaf tile grid is 8x16; eight registered data stages (leaf+4+3) before any
optional final response register, plus explicit metadata capture if used.
""",
    CASES[1]: """Two 48x48 K64 arrays, target 225MHz (4.444444444ns), U280.
Original barely failed route with FOUR conflicts. First patch made 36 8x8 leaves,
but 36x48=1728 candidate bits still gathered in a central 36-way mux, producing
98656 conflicts. A later rewrite was rejected because it removed forwarding
reset/clear and clear_phase, corrupting a second job. DO NOT reuse that compute
change. Work from original RTL and change only readout in gemm_engine.
There is result_req_ready/result_rsp_valid/result_rsp_ready and one outstanding
result. req_accept samples row/col. Capture raw accumulator leaf values on this
acceptance edge, as the old design did, so a concurrent accepted start cannot make
the response observe a later job. Pipeline only those captured candidates onward.
Use 12x12 4x4 tile grid, then 12->6->3->2->1 in each axis. Align odd nodes.
Replace the global stalled rsp_pipe with a readout transaction tracker and a final
held response. Reset clears all live readout tokens. Preserve result_req_ready
legality checks and error reporting. RESULT_RSP_LATENCY may be a minimum padding
latency, with physical tree stages adding explicitly documented response cycles.
Keep original clear_phase, systolic_pe_int16, operand memories, and compute logic.
Top already handles variable response wait and should be unchanged.
""",
    CASES[2]: """Two 48x48 K96 arrays, target 225MHz (4.444444444ns), U280.
Original had 19865 conflicting nets after a prior placement failure demanded
44590 SLR crossings versus 23040 available. Original combinational row/column
grouping did not add data registers before rd1_data. First patch used 16 12x12
leaves and central final collection; route aborted at global congestion level7.
Second patch selected twelve interleaved row-offset lanes, each spanning four
nonadjacent rows and all48 columns (192 raw words per first register); it also
aborted at congestion7. Avoid these spatially scattered first-stage cones.
Use contiguous 4x4 leaves and the fully registered 12x12 two-axis tree. Preserve
the original compute and GEMM PE. result_read_mux currently assumes fixed s0/s1/s2
latency and treats missing engine valid as error. Replace only its readout wait
with a one-outstanding pending request that waits for the SELECTED engine's actual
result_valid, holds rsp_data/error under backpressure, and handles invalid requests
without issuing an engine read. Preserve request bitfield encoding and status.
Ports already include result_valid: no extra ports needed. Reset cancels pending
transactions. Explain which clock samples the accumulator relative to result_rd_en.
""",
    CASES[3]: """Two 32x48 K96 GEMMs and one 128x1024 GEMV with8 lanes/row,
target250MHz (4ns), U280. Original75030conflicts, worst placed paths GEMM accum ->
top.read_first_val. Most sampled router overlaps additionally name shared GEMV
step address -> distributed weight RAMs. Readout repair is plausible but may not
be sufficient for the independent address problem. First candidate was halted
because gemv_engine was byte-unchanged: assign read_data_s48=accum[read_row_idx].
Fix BOTH engines, including GEMV raw reads and both operands of sum/difference
reads. GEMM uses 8x12 contiguous4x4 tiles then bounded registered tree. GEMV uses
contiguous groups of FOUR rows into local registers, then pairwise registered
32->16->8->4->2->1. Existing engine read_data_valid ports must be connected.
Top currently ignores read_data_valid and captures first/second values one cycle
apart. Change only readout FSM to issue a pulse for the first read, wait for that
engine's valid, then (for GEMV pair modes) issue the second row and wait again.
Latch original request and done/error qualification consistently, preserve signed
49-bit add/sub and the64bit response layout, and hold output under backpressure.
Do not leave a second unpatched accum[...] path or a fixed one-cycle capture.
Do not change GEMV compute, reduction pipeline, weight address distribution or
start dispatch yet: this isolates the readout repair. Record those residual risks.
""",
}

def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(path.suffix + '.tmp')
    temp.write_text(json.dumps(value, indent=2) + '\n')
    temp.replace(path)

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def hashes(path):
    return {str(p.relative_to(path)): sha(p) for p in sorted(path.rglob('*')) if p.is_file()}

def setup():
    if (ROOT / 'manifest.json').exists():
        raise RuntimeError('Existing experiment is immutable; use a new root.')
    shutil.copytree(OLD / 'runtime', ROOT / 'runtime', ignore=shutil.ignore_patterns('__pycache__'))
    # Include the separately tested parser fix, with explicit source provenance.
    shutil.copy2(REPO / 'multigent/agents/source_checks.py', ROOT / 'runtime/multigent/agents/source_checks.py')
    records = []
    for case in CASES:
        original = OLD / 'runs' / case
        root = ROOT / 'runs' / case
        shutil.copytree(original / 'architecture', root / 'architecture')
        shutil.copytree(original / 'inputs/original-rtl', root / 'inputs/original-rtl')
        shutil.copy2(original / 'state/seed.json', root / 'original-state.json')
        (root / 'hint.md').write_text(COMMON + '\nCASE EVIDENCE AND REQUIRED INTEGRATION\n' + HINTS[case])
        records.append({'case': case, 'original_rtl': hashes(root / 'inputs/original-rtl'),
                        'architecture': hashes(root / 'architecture'), 'hint_sha256': sha(root / 'hint.md')})
    save(ROOT / 'manifest.json', {'date': '2026-12-08', 'model': 'gpt-5.3-codex',
        'study': 'MANUALLY_REFINED_ACCUMULATOR_READOUT', 'trials': records,
        'verification_scope': 'static and focused readout checks; full arithmetic regression not run',
        'latency_exception': 'Added readout response cycles explicitly authorized by user.',
        'runtime_sources': hashes(ROOT / 'runtime'), 'driver_sha256': sha(Path(__file__)),
        'accounting': 'Separate usage.jsonl per candidate; no reuse of December3 $15 ledger',
        'initial_plan': 'one sharpened generation per case, independent review, bounded evidence-driven retries'} )
    print(json.dumps({'prepared': str(ROOT), 'cases': list(CASES)}))

def configure(root):
    from dotenv import load_dotenv
    import verilator
    load_dotenv(TEAM / '.env', override=False)
    os.environ.pop('NPU_CAMPAIGN_BUDGET_DB', None)
    os.environ.update(NPU_WORKSPACE_ROOT=str(root), NPU_AGENT_MODEL='gpt-5.3-codex',
        NPU_AGENT_ALLOWED_MODELS='gpt-5.3-codex', NPU_AGENT_REASONING_EFFORT=os.environ.get('READOUT_REASONING_EFFORT', 'high'),
        NPU_AGENT_MAX_OUTPUT_TOKENS=os.environ.get('READOUT_MAX_OUTPUT_TOKENS', '32768'), NPU_AGENT_VERBOSITY='low',
        NPU_DATASET_USAGE_LEDGER=str(root / 'usage.jsonl'), NPU_TOOL_QUEUE_EDA_SLOTS='2',
        NPU_TOOL_QUEUE_SIMULATION_SLOTS='2', NPU_VIVADO_MAX_THREADS='8')
    vroot = Path(verilator.__file__).resolve().parent
    os.environ['VERILATOR_ROOT'] = str(vroot)
    os.environ['PATH'] = os.pathsep.join((str(vroot / 'bin'), str(TEAM / '.venv/bin'), os.environ.get('PATH', '/usr/bin:/bin')))
    os.environ['MAKEFLAGS'] = '-j8 CXX=g++ LINK=g++ AR=ar CFG_CXXFLAGS_PCH_I=-include'
    sys.path.insert(0, str(ROOT / 'runtime'))

def generate(case, attempt, parent=None, feedback_file=None):
    case_root = ROOT / 'runs' / case
    root = case_root / attempt
    if root.exists():
        raise RuntimeError('Use a fresh attempt name')
    shutil.copytree(parent or case_root / 'inputs/original-rtl', root / 'rtl')
    configure(root)
    from multigent.intake.request_builder import build_rtl_context
    from multigent.agents.rtl_generator import RTLGeneratorAgent
    state = json.loads((case_root / 'original-state.json').read_text())
    context = build_rtl_context(user_request=state['user_request'], architecture_dir=case_root / 'architecture')
    context.update(allow_accumulator_readout_latency_change=True,
                   execution_configuration={'verification_mode': 'STATIC_ONLY', 'functional_verification': 'NOT_RUN'})
    allowed = {
        CASES[0]: ['result_selector', 'gemm_engine', 'b0001_03_gated_ffn_top'],
        CASES[1]: ['gemm_engine'],
        CASES[2]: ['gemm_engine', 'result_read_mux'],
        CASES[3]: ['gemm_engine', 'gemv_engine', 'b0002_10_hybrid_top'],
    }[case]
    all_modules = [m['name'] for m in context['frozen_architecture']['module_manifest']['modules']]
    hint = (case_root / 'hint.md').read_text()
    if feedback_file:
        hint += '\nINDEPENDENT REVIEW OF PREVIOUS CANDIDATE\n' + Path(feedback_file).read_text()
    feedback = {'source': 'codex_manual_physical_analysis', 'frozen_verifier': True,
        'repair_plan': {'affected_modules': allowed, 'protected_modules': [m for m in all_modules if m not in allowed],
                        'recommended_change': hint, 'regression_required': 'FULL'},
        'scope': 'Accumulator readout and necessary response-wait integration only'}
    save(root / 'context.json', context)
    save(root / 'feedback.json', feedback)
    save(root / 'input-hashes.json', hashes(root / 'rtl'))
    save(root / 'execution.json', {
        'model':'gpt-5.3-codex', 'reasoning_effort':os.environ['NPU_AGENT_REASONING_EFFORT'],
        'max_output_tokens':int(os.environ['NPU_AGENT_MAX_OUTPUT_TOKENS']),
        'driver_sha256':sha(Path(__file__)), 'frozen_verifier':True,
        'generation_parent':str(parent or case_root / 'inputs/original-rtl')})
    agent = RTLGeneratorAgent(model='gpt-5.3-codex')
    result = agent.run(context, task_type='SYNTHESIS_REPAIR', feedback=feedback,
                       output_dir=root / 'rtl', run_id=f'readout-refinement-{case}-{attempt}')
    save(root / 'generation.json', result)
    save(root / 'output-hashes.json', hashes(root / 'rtl'))
    print(json.dumps({'case': case, 'attempt': attempt, 'status': result['status'], 'changed_modules': result['changed_modules']}))

def physical(case, attempt):
    case_root = ROOT / 'runs' / case
    root = case_root / attempt
    configure(root)
    review = json.loads((root / 'review.json').read_text())
    if review.get('decision') != 'APPROVE' or review.get('rtl_sha256') != hashes(root / 'rtl'):
        raise RuntimeError('Independent review must approve these exact sources')
    from multigent.tools.verilator import run_verilator_lint
    from multigent.tools.vivado import prepare_bundle, run_bundle
    state = json.loads((case_root / 'original-state.json').read_text())
    manifest = json.loads((case_root / 'architecture/module_manifest.json').read_text())
    top = manifest.get('top') or manifest.get('top_module') or next(m['name'] for m in manifest['modules'] if m.get('is_top'))
    lint = run_verilator_lint(rtl_dir=root / 'rtl', top_module=top, report_path=root / 'lint.json')
    if lint['status'] != 'PASS':
        print(json.dumps({'case':case,'status':'LINT_FAILED','errors':lint['error_diagnostics']}))
        return
    evidence = {'status':'STATIC_CHECKS_PASS', 'verification_mode':'STATIC_ONLY',
        'functional_verification':'NOT_RUN', 'verilator':lint,
        'checks':{k:{'status':'NOT_RUN'} for k in ('cocotb_regression','protocol_checks','coverage_checks')},
        'independent_review':review, 'focused_readout_check':review.get('focused_readout_check')}
    save(root / 'verification.json', evidence)
    config = dict(state['vivado_config'])
    config.update(dataset_scope='MANUALLY_REFINED_ACCUMULATOR_READOUT', collect_one_optimization=False)
    if not (root / 'physical/manifest.json').exists():
        prepare_bundle(root / 'rtl', root / 'physical', top, config, evidence, allow_static_only=True)
        if os.environ.get('READOUT_DIAGNOSTICS') == '1':
            bundle = root / 'physical'
            manifest = json.loads((bundle / 'manifest.json').read_text())
            original_tcl = sha(bundle / 'run.tcl')
            tcl = (bundle / 'run.tcl').read_text().replace('\nroute_design\n',
                '\nreport_utilization -hierarchical -file pre_route_hierarchy.rpt\n'
                'catch {report_utilization -slr -file pre_route_slr_utilization.rpt}\n'
                'catch {report_high_fanout_nets -max_nets 50 -file pre_route_high_fanout.rpt}\n'
                'write_checkpoint -force pre_route.dcp\nroute_design\n', 1)
            (bundle / 'run.tcl').write_text(tcl)
            manifest['files']['run.tcl'] = sha(bundle / 'run.tcl')
            manifest['diagnostic_additions'] = {
                'scope':'Read-only pre-route reports and checkpoint; implementation commands unchanged',
                'original_adapter_tcl_sha256':original_tcl}
            save(bundle / 'manifest.json', manifest)
    else:
        frozen = json.loads((root / 'physical/manifest.json').read_text())
        for name, digest in hashes(root / 'rtl').items():
            if frozen['files'].get('rtl/' + name) != digest:
                raise RuntimeError('Prepared bundle describes different RTL')
        if frozen['top_module'] != top or any(frozen['config'].get(k) != config.get(k)
                                               for k in ('part', 'period_ns', 'clock_port', 'xdc')):
            raise RuntimeError('Prepared bundle describes different physical constraints')
    result = run_bundle(root / 'physical', executable='/tools/Xilinx/Vivado/2023.2/bin/vivado', timeout=21600)
    print(json.dumps({'case':case,'attempt':attempt,'result':result}))

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=('setup','generate','physical'))
    parser.add_argument('--case', choices=CASES)
    parser.add_argument('--attempt', default='r1')
    parser.add_argument('--parent', type=Path)
    parser.add_argument('--feedback-file', type=Path)
    args = parser.parse_args()
    if args.action == 'setup': setup()
    elif args.action == 'generate': generate(args.case, args.attempt, args.parent, args.feedback_file)
    else: physical(args.case, args.attempt)
