"""Replay nine generalizable stopped-contract repairs, then rerun native flows.

Original model-authored patches are replayed deterministically with full schema
and semantic validation. Fresh ContractReviewer approval is still mandatory.
The unusual check-node lifecycle proposal is deliberately excluded.
"""
from __future__ import annotations
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

import novel_discovery as base

STUDY=Path(__file__).resolve().parents[1]
PARENT=base.ROOT
ROOT=PARENT.parent/'novel-metadata-recovery-20261210'
NAME=ROOT.name
REPORT=STUDY/'reports'/NAME
EXCLUDED='n12-09-check-node16x12'


def setup():
    if ROOT.exists():raise RuntimeError('Refusing to overwrite recovery experiment')
    ROOT.mkdir()
    shutil.copytree(PARENT/'runtime',ROOT/'runtime',ignore=shutil.ignore_patterns('__pycache__','.pytest_cache'))
    helper=STUDY.parents[1]/'orchestration/draft_serialization_patch.py'
    shutil.copy2(helper,ROOT/'runtime/multigent/orchestration/draft_serialization_patch.py')
    patcher=ROOT/'runtime/multigent/orchestration/architect_revision_patch.py'
    text=patcher.read_text()
    old='from typing import Any, Mapping\n'
    assert text.count(old)==1
    text=text.replace(old,old+'\nfrom .draft_serialization_patch import draft_serialization_order_addition, draft_lifecycle_locator_addition\n',1)
    old='''        _check_scope(parts, op, prior, new_value, feedback, frozen=frozen,
                     draft_port_edit=draft_port_edit or draft_domain_edit or draft_operation_metadata or draft_scalar_list_edit)'''
    new='''        draft_serialization = draft_serialization_order_addition(
            candidate, feedback, parts, op, prior, new_value, frozen=frozen)
        draft_locator = draft_lifecycle_locator_addition(
            candidate, feedback, parts, op, prior, new_value, frozen=frozen)
        _check_scope(parts, op, prior, new_value, feedback, frozen=frozen,
                     draft_port_edit=draft_port_edit or draft_domain_edit or draft_operation_metadata or draft_scalar_list_edit or draft_serialization or draft_locator)'''
    assert text.count(old)==1
    patcher.write_text(text.replace(old,new,1))
    node=ROOT/'runtime/multigent/orchestration/architect_node.py'
    text=node.read_text();old='    patch = agent.run_structured(\n'
    assert text.count(old)==1
    node.write_text(text.replace(old,'    if not frozen:\n        from .draft_serialization_patch import GUIDANCE\n        task += GUIDANCE\n'+old,1))
    shutil.copy2(STUDY/'scripts/novel_discovery.py',ROOT/'base_driver.py')
    shutil.copy2(Path(__file__),ROOT/'driver.py')
    # The driver imports the frozen generalized base beside itself.
    old=(ROOT/'driver.py').read_text()
    (ROOT/'driver.py').write_text(old.replace('import novel_discovery as base','import base_driver as base',1))
    source=base.read(PARENT/'manifest.json')
    manifest={'cohort':NAME,'prepared_at':base.now(),'parent_cohort':str(PARENT),
              'model':'gpt-5.3-codex','api_cap_usd':30,'budget_db':str(PARENT/'budget.sqlite3'),
              'accounting':'Shares the original $30 cap and remaining balance; no reset or new allowance.',
              'driver_sha256':base.sha(ROOT/'driver.py'),'base_driver_sha256':base.sha(ROOT/'base_driver.py'),
              'max_live_workers':6,'max_api_calls_per_run':14,'max_physical_submissions_per_run':2,
              'verification':'STATIC_ONLY; functional NOT_RUN',
              'start_mode':'Replay the exact saved model patch, validate completely, then obtain fresh review and continue to RTL/PPA.',
              'excluded':{'design_id':EXCLUDED,'reason':'Lifecycle type/overlap semantics and added out-of-contract error behavior require manual analysis.'},
              'runs':[]}
    for entry in source['runs']:
        parent=Path(entry['root']);state=base.read(parent/'state/latest.json')
        if state.get('status')!='FAILED' or entry['run_id']==EXCLUDED:continue
        run_id='meta-r1-'+entry['run_id'];folder=ROOT/'runs'/run_id
        (folder/'logs').mkdir(parents=True)
        for name in ('request.md','spec.json','constraints.xdc'):
            shutil.copy2(parent/name,folder/name)
        config=base.read(parent/'run-config.json')
        config.update(xdc=str(folder/'constraints.xdc'),dataset_scope=NAME)
        base.save(folder/'run-config.json',config)
        base.save(folder/'parent-state.json',state)
        base.save(folder/'saved-patch.json',state['architecture_conflict']['rejected_patch'])
        manifest['runs'].append({'run_id':run_id,'parent_design_id':entry['run_id'],'root':str(folder),
            'parent_root':str(parent),'parent_state_sha256':base.sha(parent/'state/latest.json'),
            'prompt_sha256':base.sha(folder/'request.md'),'config_sha256':base.sha(folder/'run-config.json'),
            'xdc_sha256':base.sha(folder/'constraints.xdc'),'status':'PREPARED'})
    assert len(manifest['runs'])==9
    manifest['runtime_sha256']={str(p.relative_to(ROOT/'runtime')):base.sha(p)
        for p in sorted((ROOT/'runtime').rglob('*')) if p.is_file() and '__pycache__' not in p.parts}
    manifest['runtime_differences']={name:{'before':base.sha(PARENT/'runtime'/name) if (PARENT/'runtime'/name).exists() else None,
                                         'after':h} for name,h in manifest['runtime_sha256'].items()
        if not (PARENT/'runtime'/name).exists() or base.sha(PARENT/'runtime'/name)!=h}
    base.save(ROOT/'manifest.json',manifest)
    print(json.dumps({'prepared':9,'excluded':EXCLUDED,'runtime_differences':list(manifest['runtime_differences'])}))


def offline_one(run_id):
    sys.path.insert(0,str(ROOT/'runtime'))
    from multigent.orchestration.architect_revision_patch import apply_architect_revision_patch
    from multigent.agents.architect import ArchitectAgent,ARCHITECT_OUTPUT_SCHEMA
    from jsonschema import Draft202012Validator
    import yaml
    entry=next(x for x in base.read(ROOT/'manifest.json')['runs'] if x['run_id']==run_id)
    folder=Path(entry['root']);state=base.read(folder/'parent-state.json')
    feedback=state['architecture_conflict'];previous=feedback['candidate_contract']
    patch=base.read(folder/'saved-patch.json')
    record={'run_id':run_id,'parent_design_id':entry['parent_design_id'],'model_calls':0,
            'parent_contract_sha256':hashlib.sha256(json.dumps(previous,sort_keys=True).encode()).hexdigest(),
            'patch_sha256':base.sha(folder/'saved-patch.json')}
    try:
        candidate=apply_architect_revision_patch(previous,feedback,patch,frozen=False)
        schema=ArchitectAgent(model='gpt-5.3-codex').load_output_schema(ARCHITECT_OUTPUT_SCHEMA)
        Draft202012Validator(schema).validate(candidate)
        ArchitectAgent._validate_contract_references(candidate)
        folder.joinpath('architecture').mkdir(exist_ok=True)
        for key in ('architecture_contract','interface_contract','acceptance_criteria'):
            (folder/'architecture'/f'{key}.yaml').write_text(yaml.safe_dump(candidate[key],sort_keys=False))
        base.save(folder/'architecture/module_manifest.json',candidate['module_manifest'])
        base.save(folder/'architecture/architect_result.json',candidate)
        base.save(folder/'replayed-contract.json',candidate)
        record.update(status='VALIDATED_READY_FOR_FRESH_REVIEW',
                      candidate_sha256=base.sha(folder/'replayed-contract.json'),edits=len(patch['edits']))
    except Exception as exc:
        record.update(status='STILL_BLOCKED',error=type(exc).__name__+': '+str(exc))
    base.save(folder/'offline-replay.json',record)
    print(json.dumps(record))


def offline():
    results=[]
    for entry in base.read(ROOT/'manifest.json')['runs']:
        env=base.environment(Path(entry['root']))
        env['PYTHONPATH']=str(ROOT/'runtime')
        done=subprocess.run([str(base.PYTHON),str(ROOT/'driver.py'),'offline-one','--run-id',entry['run_id']],
             cwd=ROOT,env=env,text=True,capture_output=True,timeout=90)
        if done.returncode:raise RuntimeError(done.stderr[-2500:])
        result=base.read(Path(entry['root'])/'offline-replay.json');results.append(result)
        print(json.dumps({k:result[k] for k in ('run_id','status','error') if k in result}))
    base.save(ROOT/'offline-replay.json',results)


def configure():
    base.ROOT=ROOT;base.COHORT=NAME;base.REPORT=REPORT
    base.BUDGET_DB=PARENT/'budget.sqlite3'
    original=base.state_for
    def state_for(entry):
        result=original(entry)
        proof=base.read(Path(entry['root'])/'offline-replay.json',{})
        if proof.get('status')!='VALIDATED_READY_FOR_FRESH_REVIEW':
            raise RuntimeError('Do not launch a blocked or unvalidated replay')
        assert base.sha(Path(entry['root'])/'replayed-contract.json')==proof['candidate_sha256']
        result.update(architecture_status='READY',architecture_version=1,
            architecture_revision=0,architecture_frozen=False,
            history=[{'stage':'deterministic_saved_patch_replay','status':'VALIDATED',
                      'parent_design_id':entry['parent_design_id'],'model_calls':0}])
        return result
    base.state_for=state_for


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('action',choices=('setup','offline','offline-one','preflight','launch','worker'))
    p.add_argument('--run-id');p.add_argument('--preflight',action='store_true')
    a=p.parse_args()
    if a.action=='setup':setup()
    elif a.action=='offline':offline()
    elif a.action=='offline-one':offline_one(a.run_id)
    else:
        configure()
        # Base preflight normally expects a new architect; repaired drafts start
        # at fresh contract review. Worker graph construction remains identical.
        if a.action=='worker':base.worker(a.run_id,a.preflight)
        else:getattr(base,a.action)()
