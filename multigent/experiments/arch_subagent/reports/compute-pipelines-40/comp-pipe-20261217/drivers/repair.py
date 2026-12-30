"""Release an isolated, already simulated trial with the applicable agent guidance."""
import sys
from pathlib import Path
from zipfile import ZipFile
import json
from campaign import base,bench,release,save,check,run
action=sys.argv[1]
w=Path(sys.argv[2]).resolve()
assert w.parent.parent==base/'runs' and w.name.startswith('consumer-local-codex-r') and int(w.name.split('-r')[-1])>2
assert bench.read(w/'experiment.json')['arm']==w.name
check(w)
if action=='release':
    assert (w/'guide.txt').stat().st_size>100
    release(w)
    fp=w/'rule.md'
    with fp.open('a') as f:
        f.write('\n## Conditional repair for this trial\n\n'+(w/'guide.txt').read_text())
    r=bench.read(w/'release.json')
    r.update(rule=bench.digest(fp),guide=bench.digest(w/'guide.txt'))
    m=bench.read(w/'physical/manifest.json')
    arch,attempt,_=bench.locate(w.parent.name)
    with ZipFile(arch) as z:
        original=json.loads(z.read(attempt+'/manifest.json'))
        assert original['config']==m['config'] and original['top_module']==m['top_module']
        assert original['files'].get('constraints.xdc')==m['files'].get('constraints.xdc')
    save(w/'release.json',r)
elif action=='run':
    r=bench.read(w/'release.json')
    for key,fn in [('guide','guide.txt'),('rule','rule.md'),('experiment','experiment.json'),('receipt','verification.json'),('manifest','physical/manifest.json')]:
        assert r[key]==bench.digest(w/fn)
    assert not (w/'worker.json').exists() and not (w/'physical/result.json').exists()
    run(w)
    assert (w/'physical/result.json').exists()
else: raise ValueError(action)
