"""Architecture and review only; no RTL generation or implementation invocation."""
import hashlib
import json
import os
from pathlib import Path
import sys
import shutil
from datetime import datetime, timezone
import argparse
from dotenv import load_dotenv

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('run_id')
parser.add_argument('--archive-root', type=Path, required=True)
parser.add_argument('--work-root', type=Path, required=True)
parser.add_argument('--env-file', type=Path)
parser.add_argument('--resume', action='store_true')
parser.add_argument('--from-state', type=Path, help='Start a new, separately recorded repair phase from an earlier state')
args = parser.parse_args()
REPO = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(REPO))
if args.env_file:
    load_dotenv(args.env_file, override=False)
os.environ['NPU_AGENT_MODEL'] = 'gpt-5.3-codex'
os.environ['NPU_AGENT_REASONING_EFFORT'] = 'medium'
os.environ['NPU_AGENT_MAX_OUTPUT_TOKENS'] = '32768'
os.environ['NPU_AGENT_VERBOSITY'] = 'low'
os.environ['NPU_WORKSPACE_ROOT'] = str(args.work_root.resolve() / args.run_id)

from multigent.agents.architect import ArchitectAgent, ContractValidationError
from multigent.orchestration.architect_node import make_architect_node
from multigent.orchestration.contract_review_node import make_contract_review_node, route_after_contract_review
from multigent.orchestration.routes import route_after_architect
from multigent.intake.request_builder import build_rtl_context

id = args.run_id
work = Path(os.environ['NPU_WORKSPACE_ROOT'])
work.mkdir(parents=True, exist_ok=True)
STUDY = REPO / 'multigent/experiments/arch_subagent'
record = json.loads((STUDY / 'data/trajectories' / (id + '.json')).read_bytes())
source = args.archive_root / record['archive_key'] / 'request.txt'
prompt = source.read_text()
(work / 'request.txt').write_text(prompt)
receipt = {'run_id': id, 'kind': 'fresh_architecture_and_review_only', 'started_at': datetime.now(timezone.utc).isoformat(),
           'prompt_sha256': hashlib.sha256(source.read_bytes()).hexdigest(), 'model': 'gpt-5.3-codex',
           'rtl_generator_invoked': False, 'vivado_invoked': False, 'work_directory': str(work), 'status': 'RUNNING', 'events': []}
state = {'run_id': 'frontend-recovery-' + id, 'user_request': prompt,
         'architecture_dir': str(work / 'architecture'), 'architecture_version': 0,
         'architecture_revision': 0, 'max_architecture_revisions': 6,
         'max_contract_review_revisions': 6, 'contract_review_status': 'PENDING', 'history': []}
architect = make_architect_node()
review = make_contract_review_node()


def save():
    (work / 'experiment.json').write_text(json.dumps(receipt, indent=2) + '\n')
    (work / 'state.json').write_text(json.dumps(state, indent=2) + '\n')


def merge(update):
    history = state.get('history', []) + update.get('history', [])
    state.update(update)
    state['history'] = history

if args.from_state:
    if args.resume:
        raise ValueError('Choose resume or a new repair phase')
    parent_state = json.loads(args.from_state.read_bytes())
    shutil.copytree(Path(parent_state['architecture_dir']), work / 'architecture', dirs_exist_ok=True)
    state = {**parent_state, 'run_id': 'frontend-refinement-' + id,
             'architecture_dir': str(work / 'architecture'), 'architecture_revision': 0,
             'contract_review_revision': 0, 'history': []}
    receipt['kind'] = 'new_repair_phase_from_saved_candidate'
    receipt['parent_state'] = str(args.from_state)
    receipt['parent_state_sha256'] = hashlib.sha256(args.from_state.read_bytes()).hexdigest()
    receipt['parent_architecture_revisions'] = parent_state.get('architecture_revision')
if args.resume:
    receipt = json.loads((work / 'experiment.json').read_bytes())
    state = json.loads((work / 'state.json').read_bytes())
    receipt.setdefault('interruptions', []).append({'status': receipt['status'], 'error': receipt.pop('error', None)})
    receipt['status'] = 'RUNNING'
save()
try:
    for step in range(18):
        update = architect(state)
        merge(update)
        receipt['events'].append({'stage': 'architect', 'status': update['architecture_status'],
                                  'revision': state['architecture_revision']})
        print(id, receipt['events'][-1], flush=True)
        save()
        next_stage = route_after_architect(state)
        if next_stage == 'architect':
            continue
        if next_stage != 'contract_reviewer':
            receipt['status'] = 'ARCHITECT_STOP'
            break
        merge(review(state))
        receipt['events'].append({'stage': 'contract_reviewer', 'status': state['contract_review_status'],
                                  'findings': state['contract_review_result']['findings']})
        print(id, receipt['events'][-1], flush=True)
        save()
        next_stage = route_after_contract_review(state)
        if next_stage == 'generation_start':
            context = build_rtl_context(user_request=prompt, architecture_dir=Path(state['architecture_dir']))
            (work / 'rtl-handoff-context.json').write_text(json.dumps(context, indent=2) + '\n')
            receipt['status'] = 'READY_FOR_RTL'
            break
        if next_stage != 'architect':
            receipt['status'] = 'REVIEW_STOP'
            break
    else:
        receipt['status'] = 'STAGE_LIMIT'
except Exception as exc:
    receipt['status'] = 'ERROR'
    receipt['error'] = f'{type(exc).__name__}: {exc}'
    print(id, receipt['error'], flush=True)
finally:
    receipt['finished_at'] = datetime.now(timezone.utc).isoformat()
    save()
    print(id, receipt['status'], flush=True)
