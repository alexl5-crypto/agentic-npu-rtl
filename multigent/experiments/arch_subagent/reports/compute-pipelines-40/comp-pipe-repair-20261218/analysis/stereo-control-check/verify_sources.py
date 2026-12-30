import hashlib, json
from pathlib import Path
from zipfile import ZipFile
base = Path(__file__).resolve().parent
zip_path = Path('/home/alex/arch_subagent_experiments/multigent/experiments/arch_subagent/data/evidence/inspector-b0001-04-stereo.zip')
physical = base / '../../../comp-pipe-20261218/runs/b0001-04-stereo/consumer-local-codex-r03/physical'
def sha(dat): return hashlib.sha256(dat).hexdigest()
def check_source(local, man, res):
    manifest = json.loads(man)
    result = json.loads(res)
    assert sha(man) == result['manifest_sha256']
    actual = {'rtl/'+p.name:sha(p.read_bytes()) for p in (base/local).glob('*.sv')}
    expect = {k:v for k,v in manifest['files'].items() if k.endswith('.sv')}
    assert actual and actual==expect
    print(local, result['metrics']['wns_ns'], 'ns; manifest SHA256',sha(man))
    for k,v in actual.items(): print(k, v)
with ZipFile(zip_path) as z:
    path='synthesis/av2-r1-p1-v0-attempt10/'
    check_source('archive', z.read(path+'manifest.json'), z.read(path+'result.json'))
check_source('lego03',(physical/'manifest.json').read_bytes(), (physical/'result.json').read_bytes())
print('testbench SHA256', sha((base/'tb_stereo_tail.sv').read_bytes()))
