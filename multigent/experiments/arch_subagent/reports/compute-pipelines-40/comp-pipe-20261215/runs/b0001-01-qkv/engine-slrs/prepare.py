"""Reproduce the verified fixed-source QKV bundle with only engine SLR placement."""
import hashlib
import json
from pathlib import Path
import shutil


def read(path):
    return json.loads(path.read_text())


def save(path, content):
    path.write_text(json.dumps(content, indent=2) + '\n')


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


workspace = Path(__file__).resolve().parent
source = workspace.parent / 'fixed-source'
source_physical = source / 'physical'
target = workspace / 'physical'
verification = read(source / 'verification.json')
manifest = read(source_physical / 'manifest.json')
source_files = manifest['files'].copy()
assert verification['status'] == 'PASS' and manifest['verification'] == verification
assert manifest['config']['part'] == 'xcu280-fsvh2892-2L-e'
assert manifest['config']['period_ns'] == 4.0
assert {f'rtl/{name}': digest for name, digest in verification['rtl'].items()} == {
    name: digest for name, digest in source_files.items() if name.startswith('rtl/')
}
assert {str(path.relative_to(source_physical)) for path in (source_physical / 'rtl').rglob('*.sv')} == {
    name for name in source_files if name.startswith('rtl/')
}
for name, digest in source_files.items():
    assert sha256(source_physical / name) == digest, name
    if name != 'run.tcl':
        destination = target / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source_physical / name, destination)
        assert sha256(destination) == digest, name

tcl = (source_physical / 'run.tcl').read_text()
assert tcl.count('\nplace_design\nphys_opt_design\n') == 1
tcl = tcl.replace(
    '\nplace_design\nphys_opt_design\n',
    '\nsource engine-slrs.tcl\nqkv_constrain_engine_placement\n'
    'place_design\nphys_opt_design\nqkv_check_engine_placement\n',
)
(target / 'run.tcl').write_text(tcl)
manifest['files']['run.tcl'] = sha256(target / 'run.tcl')
manifest['files']['engine-slrs.tcl'] = sha256(target / 'engine-slrs.tcl')
save(target / 'manifest.json', manifest)
shutil.copyfile(source / 'verification.json', workspace / 'verification.json')
config = read(source / 'experiment.json')
config['arm'] = 'fixed-source QKV, physical-constraint intervention'
config['placement'] = {'engine_0': 'SLR0', 'engine_1': 'SLR1', 'engine_2': 'SLR2'}
config['comparison_arm'] = str(source)
config['unchanged_verified_rtl'] = True
save(workspace / 'experiment.json', config)
comparison = read(source / 'comparison.json')
comparison['same_rtl_unconstrained_manifest_sha256'] = sha256(source_physical / 'manifest.json')
comparison['treatment_manifest_sha256'] = sha256(target / 'manifest.json')
comparison['placement_constraint_sha256'] = manifest['files']['engine-slrs.tcl']
save(workspace / 'comparison.json', comparison)
print('Prepared exact RTL and clock match to fixed-source; manifest', comparison['treatment_manifest_sha256'])
