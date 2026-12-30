"""Run isolated GPT-5.3 Architect, Reviewer and RTL phases for comp_pipe."""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
GROUP_LAUNCHER = Path(os.environ.get('COMP_PIPE_GROUP_LAUNCHER', ROOT / '.local-state/launch_moderate_runs.py'))


def group_environment(workspace: Path) -> dict[str, str]:
    if not GROUP_LAUNCHER.is_file():
        raise FileNotFoundError('The historical study runner requires a configured COMP_PIPE_GROUP_LAUNCHER. '
                                'Use the native catalog option for a standard agent run.')
    spec = importlib.util.spec_from_file_location('comp_pipe_group_launcher', GROUP_LAUNCHER)
    launcher = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(launcher)
    launcher.require_unpaused()
    return launcher.group_environment(workspace)


def save(path: Path, data: dict) -> None:
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(data, indent=2) + '\n')
    tmp.replace(path)


def worker(action: str, workspace: Path) -> None:
    from multigent.agents.architect import ArchitectAgent
    from multigent.agents.contract_reviewer import ContractReviewerAgent
    from multigent.agents.rtl_generator import RTLGeneratorAgent
    from multigent.intake.request_builder import build_rtl_context, build_verification_context
    from multigent.orchestration.artifacts import hashes

    request = (workspace/'request.md').read_text()
    config = json.loads((workspace/'experiment.json').read_text())
    model = 'gpt-5.3-codex'
    arch = workspace/'architecture'
    receipt = arch/'comp_pipe_selection.json'
    if action == 'choose':
        from multigent.comp_pipe.integration import read_catalog
        catalog, _ = read_catalog(workspace/'catalog.json')
        available = [{
            'module': c['module'], 'description': c['description'],
            'parameters': c['parameters'], 'requires': c['requires'],
        } for c in catalog['components']]
        task = (
            'Choose prebuilt RTL components for this FPGA architecture. '
            'Return a concise integration plan, not RTL or full architecture YAML. '
            'Identify the measured critical boundary, data and metadata crossing it, and '
            'the admission or buffering required to maintain the public throughput. '
            'Choose the smallest change that addresses the measured boundary. Leave working '
            'adjacent stages in place. Add a second component only for a required correctness repair. '
            'Select only application-facing components; dependency RTL will be materialized '
            'automatically. Respect exact port widths and numerical behavior. '
            'Leave the component list empty if none fits. State any schedule or latency '
            'consequences and exact operating widths.\n'
            + json.dumps({'request': request, 'catalog': available,
                          'physical_evidence': config.get('timing_evidence'),
                          'review_feedback': config.get('feedback')})
        )
        architect = ArchitectAgent(model=model)
        result = architect.run_structured(
            task=task, schema_path=Path(__file__).with_name('profile_schema.json'),
            log_name=f'comp-pipe-architect-{workspace.name}.json',
        )
        wanted = set(config['expected'])
        selected = {entry['module'] for entry in result['components']}
        known = {c['module'] for c in catalog['components']}
        save(workspace/'profile-plan.json', {
            **result, 'selected': sorted(selected), 'catalog_sha256': catalog['catalog_sha256'],
            'status': 'MATCH' if selected == wanted and selected <= known else 'MISMATCH',
        })
        return
    if action == 'select':
        result = ArchitectAgent(model=model).run(
            request, output_dir=arch, run_id=workspace.name,
            comp_pipe_catalog=workspace/'catalog.json', comp_pipe_feedback=config.get('feedback'),
        )
        entries = json.loads(receipt.read_text())['components'] if receipt.is_file() else []
        save(workspace/'selection-result.json', {
            'status': result['status'], 'selected': [entry['module'] for entry in entries],
        })
        return

    selection = json.loads(receipt.read_text())
    missing = set(config['expected']) - {entry['module'] for entry in selection['components']}
    if missing:
        raise RuntimeError(f'Architecture needs review for omitted pipeline components: {sorted(missing)}')

    if action == 'review':
        reviewed = hashes(arch)
        context = build_verification_context(user_request=request, architecture_dir=arch)
        context['comp_pipe_selection'] = selection
        result = ContractReviewerAgent(model=model).review(context, run_id=workspace.name)
        if hashes(arch) != reviewed:
            raise RuntimeError('Architecture changed during independent contract review')
        save(workspace/'contract-review.json', {**result, 'architecture_hashes': reviewed})
    elif action == 'generate':
        review = json.loads((workspace/'contract-review.json').read_text())
        if review['status'] != 'APPROVED' or review.get('architecture_hashes') != hashes(arch):
            raise RuntimeError('An approved review of the exact architecture is required for generation')
        result = RTLGeneratorAgent(model=model).run(
            build_rtl_context(user_request=request, architecture_dir=arch),
            output_dir=workspace/'rtl', run_id=workspace.name,
        )
        save(workspace/'rtl-generation.json', {key: value for key, value in result.items() if key != 'files'})


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('choose', 'select', 'review', 'generate'))
    parser.add_argument('workspace', type=Path)
    parser.add_argument('--worker', action='store_true', help=argparse.SUPPRESS)
    args = parser.parse_args()
    workspace = args.workspace.resolve()
    if args.worker:
        worker(args.action, workspace)
        return

    environment = group_environment(workspace)
    environment.update(NPU_AGENT_REASONING_EFFORT='low', NPU_AGENT_MAX_OUTPUT_TOKENS=('4096' if args.action == 'choose' else '24576'))
    code = subprocess.run([
        sys.executable, '-m', 'multigent.comp_pipe.study', args.action, str(workspace), '--worker',
    ], env=environment, cwd=ROOT, check=False).returncode
    raise SystemExit(code)


if __name__ == '__main__':
    main()
