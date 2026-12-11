"""Frozen twelve-prompt campaign: GPT-5.3, static checks, at most two submissions.

The native study graph owns architecture, review, generation and optimization.
This opt-in wrapper assigns the first failed-implementation repair to study round
one and preserves independent review for any inspector-induced rewrite.
"""
from __future__ import annotations
import argparse
from datetime import datetime, timezone
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

STUDY=Path(__file__).resolve().parents[1]
COHORT='novel-discovery-20261210'
ROOT=Path('/mnt/storage/alex/ppa-guidance-study-20261201')/COHORT
BUDGET_DB=ROOT/'budget.sqlite3'
PARENT=ROOT.parent/'accum-readout-refinement-20261208/runtime'
PYTHON=Path('/home/alex/agentic-npu-rtl-team-20261120/.venv/bin/python')
LAB_ENV=Path('/home/alex/agentic-npu-rtl-team-20261120/.local-state/launch_moderate_runs.py')
REPORT=STUDY/'reports'/COHORT


def now():return datetime.now(timezone.utc).isoformat()
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def read(p,default=None):return json.loads(p.read_text()) if p.exists() else default
def save(p,value):
    p.parent.mkdir(parents=True,exist_ok=True)
    temp=p.with_name(p.name+f'.{os.getpid()}.tmp')
    temp.write_text(json.dumps(value,indent=2)+'\n');temp.replace(p)
def load(name,path):
    spec=importlib.util.spec_from_file_location(name,path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def identity(pid):
    try:
        f=Path(f'/proc/{pid}/stat').read_text().rsplit(')',1)[1].split()
        return f[19] if f[0]!='Z' else None
    except OSError:return None


def environment(folder):
    lab=load('discovery_lab_environment',LAB_ENV)
    lab.require_unpaused()
    env=lab.group_environment(folder)
    env.update(PYTHONPATH=str(ROOT/'runtime'),PYTHONNOUSERSITE='1',
        NPU_AGENT_MODEL='gpt-5.3-codex',NPU_AGENT_ALLOWED_MODELS='gpt-5.3-codex',
        NPU_AGENT_API_MODE='responses',NPU_AGENT_REASONING_EFFORT='medium',
        NPU_AGENT_MAX_OUTPUT_TOKENS='24576',NPU_AGENT_VERBOSITY='low',
        NPU_CAMPAIGN_BUDGET_DB=str(BUDGET_DB),
        NPU_DATASET_USAGE_LEDGER=str(folder/'logs/usage.jsonl'),
        NPU_TOOL_QUEUE_EDA_SLOTS='2',NPU_TOOL_QUEUE_SIMULATION_SLOTS='2',NPU_VIVADO_MAX_THREADS='8')
    return env


def prepare():
    if ROOT.exists():raise RuntimeError('Refusing to overwrite campaign')
    cohort=read(STUDY/'cohorts'/f'{COHORT}.json')
    assert len(cohort['designs'])==12
    ROOT.mkdir()
    shutil.copytree(PARENT,ROOT/'runtime',ignore=shutil.ignore_patterns('__pycache__','.pytest_cache','.git','.env'))
    # Latest source detector catches the GEMV sibling missed by the old inspector.
    shutil.copy2(STUDY/'rules/accumulator-readout/followup/inspector.py',
                 ROOT/'runtime/multigent/agents/accumulator_readout_guard.py')
    shutil.copy2(STUDY.parents[1]/'agents/source_checks.py',ROOT/'runtime/multigent/agents/source_checks.py')
    shutil.copy2(Path(__file__),ROOT/'driver.py')
    # Run the frozen copy; repository edits cannot change running campaign behavior.
    manifest={'cohort':COHORT,'prepared_at':now(),'model':'gpt-5.3-codex',
              'flow_commit':subprocess.check_output(['git','rev-parse','HEAD'],cwd=STUDY,text=True).strip(),
              'runtime_parent':str(PARENT),'driver_sha256':sha(ROOT/'driver.py'),
              'max_live_workers':6,'max_api_calls_per_run':14,'api_cap_usd':30,
              'max_physical_submissions_per_run':2,'verification':'STATIC_ONLY; functional NOT_RUN',
              'round1_policy':'First native implementation repair after failed baseline occupies round1; otherwise one ordinary PPA optimization.',
              'runs':[]}
    for design in cohort['designs']:
        folder=ROOT/'runs'/design['design_id']
        (folder/'logs').mkdir(parents=True)
        prompt=STUDY/design['prompt_dir']/'request.md'
        shutil.copy2(prompt,folder/'request.md')
        save(folder/'spec.json',design)
        target=design['contract']
        xdc='\n'.join([
            f'create_clock -name primary -period {target["period_ns"]:.12f} [get_ports clk]',
            'set_clock_uncertainty 0.10 [get_clocks primary]',
            'set_input_delay 0.25 -clock [get_clocks primary] [get_ports -filter {DIRECTION == IN && NAME != clk}]',
            'set_output_delay 0.25 -clock [get_clocks primary] [get_ports -filter {DIRECTION == OUT}]'])+'\n'
        (folder/'constraints.xdc').write_text(xdc)
        ceilings=target['ceilings']
        config={'part':target['part'],'clock_port':'clk','period_ns':target['period_ns'],
                'xdc':str(folder/'constraints.xdc'),'dataset_scope':COHORT,'collect_one_optimization':True,
                'allow_accumulator_readout_latency_change':True,
                'ppa_requirements':{k:{'max':v} for k,v in ceilings.items()},
                'optimization_request':'Collect baseline plus one justified RTL optimization at the fixed clock/constraints. Preserve public latency bounds, throughput and exact behavior. A passing baseline should still receive its one optimization opportunity. No extra repair/third implementation; preserve failures as null PPA with diagnostics.'}
        # Native requirements format is checked in preflight before any API call.
        save(folder/'run-config.json',config)
        manifest['runs'].append({'run_id':design['design_id'],'root':str(folder),'status':'PREPARED',
                                 'prompt_sha256':sha(folder/'request.md'),
                                 'config_sha256':sha(folder/'run-config.json'),
                                 'xdc_sha256':sha(folder/'constraints.xdc')})
    manifest['runtime_sha256']={str(f.relative_to(ROOT/'runtime')):sha(f) for f in sorted((ROOT/'runtime').rglob('*'))
                               if f.is_file() and '__pycache__' not in f.parts}
    save(ROOT/'manifest.json',manifest)
    sys.path.insert(0,str(ROOT/'runtime'))
    from multigent.campaign_budget import initialize
    initialize(BUDGET_DB,limit=30)
    print(json.dumps({'prepared':12,'root':str(ROOT),'api_cap_usd':30}))


def state_for(entry):
    folder=Path(entry['root'])
    assert Path(os.environ['NPU_WORKSPACE_ROOT'])==folder
    assert os.environ['NPU_CAMPAIGN_BUDGET_DB']==str(BUDGET_DB)
    assert os.environ['NPU_AGENT_MODEL']==os.environ['NPU_AGENT_ALLOWED_MODELS']=='gpt-5.3-codex'
    for name,key in [('request.md','prompt_sha256'),('run-config.json','config_sha256'),('constraints.xdc','xdc_sha256')]:
        assert sha(folder/name)==entry[key]
    config=read(folder/'run-config.json');period=config['period_ns']
    return dict(run_id=entry['run_id'],model='gpt-5.3-codex',workspace_root=str(folder),
      user_request=(folder/'request.md').read_text(),architecture_dir=str(folder/'architecture'),
      architecture_status='PENDING',architecture_version=0,architecture_frozen=False,
      architecture_revision=0,architecture_conflict=None,max_architecture_revisions=4,
      max_contract_review_revisions=3,contract_review_status='PENDING',contract_review_revision=0,
      contract_review_hashes={},architecture_escalation=0,max_architecture_escalations=0,
      rtl_status='PENDING',rtl_task_type='INITIAL_GENERATION',rtl_files=[],rtl_context=None,
      skip_cocotb=True,retain_testbench=False,verification_only=False,verifier_status='PENDING',
      verifier_review_status='PENDING',verifier_revision=0,max_verifier_revisions=0,
      verification_status='PENDING',verification_evidence=None,verified_hashes=None,
      repair_iteration=0,repair_cycle_iteration=0,max_repair_iterations=3,
      synthesis_repair_iteration=0,max_synthesis_repair_iterations=1,
      synthesis_failure=None,synthesis_result=None,ppa_iteration=0,max_ppa_iterations=1,
      ppa_target=None,ppa_objective='critical_path_delay_ns',performance_model=None,best_candidate=None,
      retained_candidates=[],optimization_history=[],ppa_status=None,optimization_plan=None,
      needs_regression=True,diagnostic_iteration=0,max_diagnostic_iterations=0,
      patchup_enabled=True,patchup_attempted_iteration=-1,patchup_processed_hashes={},patchup_report={},
      vivado_executable='/tools/Xilinx/Vivado/2023.2/bin/vivado',vivado_timeout=10800,
      timeouts={'lint_seconds':600,'regression_seconds':600,'vivado_seconds':10800,'diagnostic_seconds':300},
      vivado_config=config,clock_period_limits_ns={'min':period,'max':period},
      history=[],errors=[],status='RUNNING',orchestration_error=None)


def round_after_failure(state,update):
    if state.get('synthesis_failure') and update.get('debugger_status')=='REPAIR_PLAN_READY':
        if state.get('ppa_iteration',0)!=0:raise RuntimeError('Round1 repair would create a third submission')
        update={**update,'ppa_iteration':1}
        update['history']=[*update.get('history',[]),{'stage':'study_round_assignment',
             'status':'FAILED_BASELINE_REPAIR_IS_ROUND1','native_task':update.get('rtl_task_type')}]
    return update


def terminal_route(state,native_route):
    if state.get('ppa_iteration',0)>=1 and state.get('synthesis_failure'):
        return 'synthesis_repair_exhausted'
    return native_route(state)


def install_profile(folder):
    from multigent import campaign_budget
    import multigent.orchestration.graph as graph
    import multigent.tools.rtl_review as review
    from multigent.orchestration.artifacts import hashes
    native_debugger=graph.make_debugger_node
    native_route=graph.route_after_synthesis
    native_synthesis=graph.synthesis_node
    native_review=review.require_codex_review
    native_reserve=campaign_budget.try_reserve
    def reserve(path,run_id,agent,request):
        with campaign_budget.connection(path) as con:
            count=con.execute('SELECT COUNT(*) FROM calls WHERE run_id=?',(run_id,)).fetchone()[0]
        if count>=14:raise campaign_budget.BudgetExhausted('PER_DESIGN_CALL_LIMIT_14')
        return native_reserve(path,run_id,agent,request)
    campaign_budget.try_reserve=reserve
    def debugger_factory(agent=None):
        node=native_debugger(agent)
        return lambda state:round_after_failure(state,node(state))
    graph.make_debugger_node=debugger_factory
    graph.route_after_synthesis=lambda state:terminal_route(state,native_route)
    def synthesis(state):
        submitted=list((folder/'synthesis').glob('*/manifest.json'))
        if len(submitted)>=2:raise RuntimeError('Hard ceiling: two physical submissions')
        return native_synthesis(state)
    graph.synthesis_node=synthesis
    def require_review(state,workspace):
        report=state.get('patchup_report') or {}
        attempted=state.get('patchup_attempted_iteration')==state.get('ppa_iteration',0)
        if not report.get('issues') and not attempted:
            if report.get('status')!='NO_TRIGGER' or report.get('rtl_sha256')!=hashes(folder/'rtl'):
                raise RuntimeError('Missing/current inspector result required for pass-through')
            return {'decision':'NO_REWRITE_NO_MANUAL_RECEIPT_NEEDED'}
        key,material=review.signature(state,workspace)
        receipt=folder/'reviews'/f'pre-{key}.json'
        save(folder/'reviews/pending.json',{'status':'AWAITING_INDEPENDENT_CODEX_REVIEW',
             'signature':key,'material':material,'receipt':str(receipt),
             'reason':'Inspector requested an RTL rewrite; GPT-5.3 cannot approve itself'})
        deadline=time.monotonic()+24*3600
        while not receipt.exists():
            if time.monotonic()>deadline:raise RuntimeError('Independent review wait expired')
            time.sleep(5)
        return native_review(state,workspace)
    review.require_codex_review=require_review
    return graph


def worker(run_id,preflight=False):
    entry=next(x for x in read(ROOT/'manifest.json')['runs'] if x['run_id']==run_id)
    folder=Path(entry['root'])
    sys.path.insert(0,str(ROOT/'runtime'))
    state=state_for(entry)
    graph=install_profile(folder)
    from multigent.orchestration.static_checks import static_route
    from multigent.orchestration.routes import route_start
    from multigent.tools.ppa_metrics import evaluate_requirements
    evaluate_requirements({'lut':0,'ff':0,'dsp':0,'bram_tiles':0},state['vivado_config']['ppa_requirements'])
    workflow=graph.build_workflow_graph()
    initial=static_route(state,route_start(state))
    expected='contract_reviewer' if state.get('architecture_status')=='READY' else 'architect'
    assert initial==expected
    if preflight:
        print(json.dumps({'run_id':run_id,'initial_stage':initial,'static_only':True,'model_calls':0,
                          'max_physical_submissions':2,'max_ppa_iterations':1}));return
    lock=(folder/'worker.lock').open('a');fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    if (folder/'state/latest.json').exists():raise RuntimeError('Use explicit recovery, not duplicate fresh generation')
    # All twelve are launched, but at most six flow workers can consume API/EDA.
    slot=None
    while slot is None:
        for i in range(6):
            candidate=(ROOT/f'worker-slot-{i}.lock').open('a')
            try:fcntl.flock(candidate,fcntl.LOCK_EX|fcntl.LOCK_NB)
            except BlockingIOError:candidate.close();continue
            slot=candidate;break
        if slot is None:
            save(folder/'worker-phase.json',{'status':'WAITING_FOR_WORKER_SLOT','updated_at':now()})
            time.sleep(5)
    save(folder/'worker-phase.json',{'status':'ACTIVE','pid':os.getpid(),'updated_at':now()})
    save(folder/'state/seed.json',state)
    try:
        final=workflow.invoke(state,{'recursion_limit':300})
        save(folder/'completion.json',{'status':final.get('status'),'finished_at':now(),
            'ppa_iteration':final.get('ppa_iteration'),'error':final.get('orchestration_error'),
            'synthesis_status':(final.get('synthesis_result') or {}).get('status'),
            'functional_verification':'NOT_RUN'})
    except BaseException as exc:
        save(folder/'worker-error.json',{'type':type(exc).__name__,'error':str(exc),'at':now()})
        raise


def preflight():
    manifest=read(ROOT/'manifest.json');rows=[]
    assert sha(ROOT/'driver.py')==manifest['driver_sha256']
    for name,digest in manifest['runtime_sha256'].items():assert sha(ROOT/'runtime'/name)==digest,name
    for entry in manifest['runs']:
        result=subprocess.run([str(PYTHON),str(ROOT/'driver.py'),'worker','--run-id',entry['run_id'],'--preflight'],
             cwd=ROOT/'runtime',env=environment(Path(entry['root'])),capture_output=True,text=True,timeout=90)
        if result.returncode:raise RuntimeError(result.stderr[-2000:])
        rows.append(json.loads(result.stdout))
    save(ROOT/'preflight.json',rows)
    print(json.dumps({'preflight_passed':len(rows),'model_calls':0}))


def launch():
    manifest=read(ROOT/'manifest.json')
    assert len(read(ROOT/'preflight.json'))==len(manifest['runs'])
    lock=(ROOT/'launch.lock').open('a');fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    for entry in manifest['runs']:
        if entry['status']!='PREPARED':raise RuntimeError('Explicit recovery needed; refusing duplicate launch')
        folder=Path(entry['root'])
        cmd=[str(PYTHON),'-u',str(ROOT/'driver.py'),'worker','--run-id',entry['run_id']]
        with (folder/'logs/console.log').open('x') as stream:
            process=subprocess.Popen(cmd,cwd=ROOT/'runtime',env=environment(folder),stdout=stream,
                         stderr=subprocess.STDOUT,start_new_session=True)
        entry.update(status='LAUNCHED',pid=process.pid,pid_birth=identity(process.pid),started_at=now())
        save(folder/'launch.json',{'command':cmd,'pid':process.pid,'pid_birth':entry['pid_birth'],
            'started_at':entry['started_at'],'model':'gpt-5.3-codex','driver_sha256':manifest['driver_sha256'],
            'budget_db':str(ROOT/'budget.sqlite3'),'personal_fallback':False})
        save(ROOT/'manifest.json',manifest)
    print(json.dumps({'launched':len(manifest['runs']),'worker_slots':6,'eda_slots':2,'api_cap_usd':30}))


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=('prepare','preflight','launch','worker'))
    parser.add_argument('--run-id');parser.add_argument('--preflight',action='store_true')
    args=parser.parse_args()
    if args.action=='worker':worker(args.run_id,args.preflight)
    else:globals()[args.action]()
