"""Regressions from the December 2026 preimplementation stops."""
import copy
import json
from pathlib import Path
from zipfile import ZipFile

import pytest
import yaml
from jsonschema import Draft202012Validator

from multigent.agents.architect import ARCHITECT_OUTPUT_SCHEMA, ArchitectAgent, ContractValidationError
from multigent.agents.source_checks import sv_port_names
from multigent.orchestration.architect_revision_patch import RevisionPatchError, apply_architect_revision_patch

STUDY = Path(__file__).resolve().parents[1] / 'experiments/arch_subagent'


def contract(run_id):
    record = json.loads((STUDY / 'data/trajectories' / f'{run_id}.json').read_bytes())
    with ZipFile(STUDY / record['evidence']['path']) as archive:
        return {'status': 'READY', 'conflicts': [], **{
            key: yaml.safe_load(archive.read('architecture/' + filename))
            for key, filename in (
                ('architecture_contract', 'architecture_contract.yaml'),
                ('interface_contract', 'interface_contract.yaml'),
                ('module_manifest', 'module_manifest.json'),
                ('acceptance_criteria', 'acceptance_criteria.yaml'))}}


@pytest.mark.parametrize('expression', ['((K_DEPTH<=1)?1:$clog2(K_DEPTH))-1:0',
                                         '((K_DEPTH==1)?1:$clog2(K_DEPTH))-1:0',
                                         'max_width(K_DEPTH, 2)-1:0'])
def test_port_width_operators_and_nested_commas(expression):
    text = f'module engine(input logic [{expression}] idx, output logic ack); endmodule'
    assert sv_port_names(text, 'engine') == {'idx', 'ack'}


def test_port_defaults_with_nested_arguments_and_strings():
    source = 'module x(input logic a = f(1, 2), input string label = "a,b", output logic z); endmodule'
    assert sv_port_names(source, 'x') == {'a', 'label', 'z'}


@pytest.mark.parametrize('run_id', ['toy1-h02-groups6x24', 'toy1-h03-groups4x48'])
def test_archived_alias_deletions_require_review_and_unapproved_draft(run_id):
    previous = contract(run_id)
    evidence = json.loads((STUDY / 'reports/archive-20261207/preimplementation-detail-evidence.json').read_bytes())
    row = evidence['runs'][run_id]
    names = row['initial_interface_mismatch']['extra_interface_signals']
    top = previous['module_manifest']['top']
    edits = [{'op': 'remove', 'path': prefix + '/name=' + name, 'value_json': '',
              'reason': 'Remove the reviewer-identified extra handshake'}
             for name in names for prefix in ('/interface_contract/signals',
                 '/module_manifest/modules/name=' + top + '/ports')]
    patch = {'status': 'PATCH_READY', 'edits': edits, 'issue': ''}
    feedback = {'source': 'contract_reviewer', 'findings': [{
        'contract_path': ', '.join(names), 'requested_change': 'Remove these extra signals'}]}
    before = copy.deepcopy(previous)
    repaired = apply_architect_revision_patch(previous, feedback, patch, frozen=False)
    assert len(repaired['interface_contract']['signals']) == 11
    assert len(repaired['module_manifest']['modules'][0]['ports']) == 11
    assert previous == before
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(previous, feedback, patch)
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(previous, {'source': 'contract_reviewer', 'findings': []}, patch, frozen=False)


def test_ffn_index_ranges_derive_counts_and_preserve_legacy_checks():
    from multigent.tests.test_architect import FakeArchitectAgent
    previous = FakeArchitectAgent().run_structured()
    archived = contract('b0002-03-gated-ffn')['architecture_contract']
    previous['architecture_contract']['dimensions'].extend(copy.deepcopy(archived['dimensions']))
    previous['architecture_contract']['parameters'].extend(copy.deepcopy(archived['parameters']))
    for dim in previous['architecture_contract']['dimensions'][-4:]:
        dim['maximum'] -= 1
    with pytest.raises(ContractValidationError, match='lies outside'):
        ArchitectAgent._validate_contract_references(previous)
    tagged = copy.deepcopy(previous)
    for dim in tagged['architecture_contract']['dimensions'][-4:]:
        dim['range_kind'] = 'index'
    ArchitectAgent.derive_index_dimensions(tagged)
    Draft202012Validator(json.loads(ARCHITECT_OUTPUT_SCHEMA.read_bytes())).validate(tagged)
    ArchitectAgent._validate_contract_references(tagged)
    assert [d['maximum'] for d in tagged['architecture_contract']['dimensions'][-4:]] == [2, 32, 64, 96]
    assert [d['maximum'] for d in previous['architecture_contract']['dimensions'][-4:]] == [1, 31, 63, 95]
    tagged['architecture_contract']['dimensions'][-4]['maximum'] = 1
    with pytest.raises(ContractValidationError, match='derived from its count'):
        ArchitectAgent._validate_contract_references(tagged)


def test_literal_index_domain_without_count_parameter():
    from multigent.tests.test_architect import FakeArchitectAgent
    candidate = FakeArchitectAgent().run_structured()
    candidate['architecture_contract']['dimensions'].append({
        'name': 'group_index', 'semantic': 'Only group zero exists.',
        'minimum': 0, 'maximum': 1, 'bound_parameter': '',
        'runtime_configurable': True, 'range_kind': 'index'})
    ArchitectAgent.derive_index_dimensions(candidate)
    ArchitectAgent._validate_contract_references(candidate)


def test_missing_referenced_draft_parameter_can_be_declared():
    from multigent.tests.test_architect import FakeArchitectAgent
    previous = FakeArchitectAgent().run_structured()
    previous['module_manifest']['modules'][0]['parameters'].append('WORD_W')
    parameter = {'name': 'WORD_W', 'default_value': '16',
                 'legality_constraint': 'positive', 'description': 'Operand word width'}
    patch = {'status': 'PATCH_READY', 'issue': '', 'edits': [{
        'op': 'add', 'path': '/architecture_contract/parameters/name=WORD_W',
        'value_json': json.dumps(parameter), 'reason': 'Declare the referenced width'}]}
    feedback = {'issue': 'module core references unknown parameter WORD_W'}
    repaired = apply_architect_revision_patch(previous, feedback, patch, frozen=False)
    ArchitectAgent._validate_contract_references(repaired)
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(previous, feedback, patch)
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(previous, {'issue': 'unrelated'}, patch, frozen=False)


def test_two_scalar_appends_in_one_patch_are_ordered_and_atomic():
    previous = {'architecture_contract': {'operations': [{'name': 'compute', 'inputs': ['a']}]}}
    patch = {'status': 'PATCH_READY', 'edits': [
        {'op': 'add', 'path': '/architecture_contract/operations/name=compute/inputs/-',
         'value_json': json.dumps(value), 'reason': 'Declare the consumed control state'}
        for value in ('busy', 'done')]}
    repaired = apply_architect_revision_patch(previous, {}, patch)
    assert repaired['architecture_contract']['operations'][0]['inputs'] == ['a', 'busy', 'done']
    assert previous['architecture_contract']['operations'][0]['inputs'] == ['a']


def test_index_maximum_is_rederived_for_each_compile_time_count():
    from multigent.tests.test_architect import FakeArchitectAgent
    candidate = FakeArchitectAgent().run_structured()
    parameter = {'name': 'BANKS', 'default_value': '1', 'legality_constraint': '1 or 2',
                 'description': 'Compile-time bank count'}
    candidate['architecture_contract']['parameters'].append(parameter)
    domain = {'name': 'bank_index', 'semantic': '0 <= bank < BANKS', 'minimum': 0,
              'maximum': 1, 'bound_parameter': 'BANKS', 'runtime_configurable': True,
              'range_kind': 'index'}
    candidate['architecture_contract']['dimensions'].append(domain)
    for count in ('1', '2'):
        parameter['default_value'] = count
        ArchitectAgent.derive_index_dimensions(candidate)
        assert domain['maximum'] == int(count)
        ArchitectAgent._validate_contract_references(candidate)
