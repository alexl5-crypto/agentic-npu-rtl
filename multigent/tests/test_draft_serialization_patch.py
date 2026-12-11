"""Narrow metadata repair regressions; frozen contracts and semantics stay protected."""
import copy
import json
from pathlib import Path
from zipfile import ZipFile
import pytest

from multigent.orchestration.architect_revision_patch import apply_architect_revision_patch, RevisionPatchError


def previous(kind='scalar', dims=None):
    dims=[] if dims is None else dims
    return {'architecture_contract':{
        'data_objects':[{'name':'data','dimensions':dims,
                         'serialization':{'kind':kind,'description':'unchanged exact layout'}}],
        'dimensions':[{'name':axis} for axis in dims]}}


def patch(value,field=False):
    return {'status':'PATCH_READY','edits':[{'op':'add' if field else 'replace',
        'path':'/architecture_contract/data_objects/name=data/serialization'+('/index_order' if field else ''),
        'value_json':json.dumps(value),'reason':'Explicit missing index_order'}]}


FEEDBACK={'issue':'scalar serialization requires index_order'}


def test_empty_scalar_order_can_be_added_as_a_field():
    p=previous();before=copy.deepcopy(p)
    fixed=apply_architect_revision_patch(p,FEEDBACK,patch([],True),frozen=False)
    assert fixed['architecture_contract']['data_objects'][0]['serialization']['index_order']==[]
    assert p==before


def test_equivalent_whole_serialization_edit_has_exactly_one_new_field():
    p=previous();value={**p['architecture_contract']['data_objects'][0]['serialization'],'index_order':[]}
    fixed=apply_architect_revision_patch(p,FEEDBACK,patch(value),frozen=False)
    assert fixed['architecture_contract']['data_objects'][0]['serialization']==value


@pytest.mark.parametrize('frozen,feedback',[(True,FEEDBACK),(False,{'issue':'unrelated issue'})])
def test_frozen_or_unrelated_repair_is_rejected(frozen,feedback):
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(previous(),feedback,patch([],True),frozen=frozen)


@pytest.mark.parametrize('kind,dims,order',[
    ('scalar',[],['row']),('scalar',['row'],[]),('llm_extension',['row'],['other']),
    ('llm_extension',['row','col'],['row','row']),('llm_extension',['row','col'],['row']),
    ('packed_encoding',['row'],['row']),('llm_extension',['row'],[{'name':'row'}])])
def test_no_guessed_axis_or_changed_layout(kind,dims,order):
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(previous(kind,dims),FEEDBACK,patch(order,True),frozen=False)


def test_explicit_extension_order_must_name_each_existing_dimension():
    p=previous('llm_extension',['row','col'])
    fixed=apply_architect_revision_patch(p,FEEDBACK,patch(['col','row'],True),frozen=False)
    assert fixed['architecture_contract']['data_objects'][0]['serialization']['index_order']==['col','row']


@pytest.mark.parametrize('field,value',[('kind','dense_tensor'),('description','changed packing')])
def test_whole_field_edit_cannot_change_other_serialization_members(field,value):
    p=previous();serial={**p['architecture_contract']['data_objects'][0]['serialization'],'index_order':[],field:value}
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(p,FEEDBACK,patch(serial),frozen=False)


def test_failed_later_edit_keeps_original_untouched():
    p=previous();before=copy.deepcopy(p)
    edits=patch([],True)
    edits['edits'].append({'op':'replace','path':'/architecture_contract/data_objects/name=data/name',
                          'value_json':'"renamed"','reason':'unrelated'})
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(p,FEEDBACK,edits,frozen=False)
    assert p==before


def locator_case():
    p={'architecture_contract':{'operations':[{'name':'lookup','lifecycle_policy':{'job_overlap':'single_inflight'}}],
       'verification_extensions':[{'id':'lifecycle.pipeline','domain':'lifecycle',
        'target':{'scope':'operation','name':'lookup'},'semantics':{'summary':'unchanged pipeline behavior'}}]}}
    locator='/operations/lookup/lifecycle_policy/job_overlap'
    feedback={'issue':f"extension lifecycle.pipeline must list '{locator}' in replaces_contract_paths"}
    edit={'status':'PATCH_READY','edits':[{'op':'add',
        'path':'/architecture_contract/verification_extensions/0/replaces_contract_paths',
        'value_json':json.dumps([locator]),'reason':'Add validator-required locator'}]}
    return p,feedback,edit


def test_locator_field_does_not_change_existing_extension_semantics():
    p,f,e=locator_case();original=copy.deepcopy(p)
    fixed=apply_architect_revision_patch(p,f,e,frozen=False)
    old=p['architecture_contract']['verification_extensions'][0]
    new=fixed['architecture_contract']['verification_extensions'][0]
    assert {k:v for k,v in new.items() if k!='replaces_contract_paths'}==old
    assert p==original


@pytest.mark.parametrize('variant',['frozen','other_owner','other_field','unrelated_feedback','new_extension'])
def test_locator_exception_cannot_add_unrequested_overrides(variant):
    p,f,e=locator_case()
    if variant=='other_owner':e['edits'][0]['value_json']='["/operations/other/lifecycle_policy/job_overlap"]'
    if variant=='other_field':e['edits'][0]['value_json']='["/operations/lookup/lifecycle_policy/reset_behavior"]'
    if variant=='unrelated_feedback':f={}
    if variant=='new_extension':e['edits'][0].update(path='/architecture_contract/verification_extensions/-',value_json='{"id":"new"}')
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(p,f,e,frozen=variant=='frozen')


REPLAY=Path(__file__).resolve().parents[1]/'experiments/arch_subagent/reports/novel-metadata-recovery-20261210/replay-inputs.zip'
REPLAY_CASES=['n12-01-adaptive-fir8x32','n12-02-image-window3x3','n12-03-stable-sort32',
              'n12-04-compact32','n12-05-packet-crc512','n12-06-ternary-classifier128',
              'n12-07-histogram16x512','n12-10-byte-rle8','n12-12-affine-gemm8x8']


@pytest.mark.parametrize('design',REPLAY_CASES)
def test_actual_rejected_model_corrections_replay_atomically(design):
    with ZipFile(REPLAY) as z:
        case=json.loads(z.read(design+'.json'))
        native_expected=json.loads(z.read('meta-r1-'+design+'/replayed-contract.json'))
    before=copy.deepcopy(case['previous'])
    fixed=apply_architect_revision_patch(case['previous'],case['feedback'],case['patch'],frozen=False)
    assert fixed==native_expected
    assert case['previous']==before
    with pytest.raises(RevisionPatchError):
        apply_architect_revision_patch(case['previous'],case['feedback'],case['patch'],frozen=True)
