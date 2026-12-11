"""Bounded draft repairs for explicit serialization and lifecycle locator metadata.

This admits a model-authored patch, not an inferred layout. It does not waive
schema, semantic validation or reviewer approval, and never edits frozen data.
"""
from __future__ import annotations
from collections.abc import Mapping


GUIDANCE = """
SERIALIZATION METADATA REPAIR
For an UNAPPROVED_DRAFT with a validator-reported missing serialization
index_order, add that field to the existing named data object, e.g.
/architecture_contract/data_objects/name=<object>/serialization/index_order.
value_json is [] for a scalar object with no dimensions, or an explicit ordered
list of that object's declared dimension names for a tensor/extension layout.
The list is one field value; do not replace a whole data object or invent axes.
Replacing serialization as a whole is accepted only when its sole difference is
the added index_order; retain kind, description and every other field exactly.
This permission does not apply to frozen contracts or authorize layout changes.
Signal taxonomy errors can be repaired on the named draft signal's semantic_class
while preserving its actual port, width, role and value semantics. Revalidate it.
Lifecycle extension replaces_contract_paths are semantic locators such as
/operations/<operation-name>/lifecycle_policy/job_overlap, not artifact-root JSON
patch paths. The edit path itself still uses /architecture_contract/.../name=...
For an existing lifecycle extension, you may add its missing
replaces_contract_paths list only with the exact owned-operation/job_overlap
locator explicitly requested by validation; no new extension body is authorized.
Never translate a scalar lifecycle enum into an object to evade a schema error,
add illegal-input behavior not requested by the user, or edit the same path twice.
"""


def _evidence(value):
    if isinstance(value, str):
        return value
    if isinstance(value, list):
        return ' '.join(_evidence(v) for v in value)
    if isinstance(value, Mapping):
        return ' '.join(_evidence(v) for k, v in value.items()
                        if k not in {'candidate_contract', 'previous_contract', 'rejected_patch'})
    return ''


def draft_serialization_order_addition(document, feedback, parts, op, prior, new_value, *, frozen):
    """True only for an explicit, valid missing-order field in an existing draft."""
    if frozen or op not in {'add', 'replace'} or len(parts) not in {4, 5}:
        return False
    if parts[:2] != ['architecture_contract', 'data_objects'] or not parts[2].startswith('name='):
        return False
    if parts[3] != 'serialization' or (len(parts) == 5 and parts[4] != 'index_order'):
        return False
    evidence = _evidence(feedback).lower()
    if 'serialization' not in evidence or 'index_order' not in evidence:
        return False
    name = parts[2][5:]
    matches = [obj for obj in document.get('architecture_contract', {}).get('data_objects', [])
               if obj.get('name') == name]
    if len(matches) != 1:
        return False
    obj = matches[0]
    serial = obj.get('serialization')
    if not isinstance(serial, Mapping) or 'index_order' in serial:
        return False
    if len(parts) == 4:
        if op != 'replace' or not isinstance(prior, Mapping) or not isinstance(new_value, Mapping):
            return False
        if set(new_value) != set(serial) | {'index_order'}:
            return False
        if any(new_value[k] != v for k, v in serial.items()):
            return False
        order = new_value['index_order']
    else:
        if op != 'add':
            return False
        order = new_value
    if not isinstance(order, list) or not all(isinstance(axis, str) for axis in order):
        return False
    dims = obj.get('dimensions')
    if not isinstance(dims, list) or not all(isinstance(axis, str) for axis in dims):
        return False
    if serial.get('kind') == 'scalar':
        return dims == [] and order == []
    declared = {d['name'] for d in document['architecture_contract'].get('dimensions', [])}
    return (serial.get('kind') in {'dense_tensor', 'llm_extension'} and bool(dims)
            and len(order) == len(set(order)) == len(dims) and set(order) == set(dims)
            and set(order) <= declared)


def draft_lifecycle_locator_addition(document, feedback, parts, op, prior, new_value, *, frozen):
    """Admit only the validator-named locator on an already declared extension."""
    if (frozen or op != 'add' or len(parts) != 4
            or parts[:2] != ['architecture_contract', 'verification_extensions']
            or parts[3] != 'replaces_contract_paths' or not parts[2].isdigit()):
        return False
    extensions = document.get('architecture_contract', {}).get('verification_extensions', [])
    index = int(parts[2])
    if index >= len(extensions):
        return False
    extension = extensions[index]
    if not isinstance(extension, Mapping) or 'replaces_contract_paths' in extension:
        return False
    target = extension.get('target', {})
    if extension.get('domain') != 'lifecycle' or target.get('scope') != 'operation':
        return False
    name = target.get('name')
    operations = [x for x in document['architecture_contract'].get('operations', []) if x.get('name') == name]
    if len(operations) != 1 or 'job_overlap' not in operations[0].get('lifecycle_policy', {}):
        return False
    locator = f'/operations/{name}/lifecycle_policy/job_overlap'
    evidence = _evidence(feedback)
    return (new_value == [locator] and 'replaces_contract_paths' in evidence and locator in evidence
            and isinstance(extension.get('id'), str) and extension['id'] in evidence)
