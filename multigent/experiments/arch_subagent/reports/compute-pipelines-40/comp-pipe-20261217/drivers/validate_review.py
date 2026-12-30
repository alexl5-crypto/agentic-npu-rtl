"""Revalidate the Dec 17 final review using the independent Vivado report parser."""
from pathlib import Path
from zipfile import ZipFile
from multigent.comp_pipe import bench
from multigent.tools.vivado import import_result
from multigent.comp_pipe.study import save
import json
base=Path(__file__).resolve().parents[1]
rows=[]
for p in sorted(base.glob('runs/*/*/physical')):
    w=p.parent
    c=w.parent.name
    archive,attempt,ref=bench.locate(c)
    with ZipFile(archive) as z:
        control=json.loads(z.read(attempt+'/manifest.json'))
        first=json.loads(z.read(attempt+'/result.json'))['metrics']
        assert first['wns_ns']==ref[0]
    m=bench.read(p/'manifest.json')
    assert m['config']==control['config'] and m['top_module']==control['top_module']
    assert m['files'].get('constraints.xdc')==control['files'].get('constraints.xdc')
    assert m['verification']==bench.read(w/'verification.json')
    assert m['verification']['status']=='PASS' and m['verification']['rtl']==bench.rtl_hashes(w/'rtl')==bench.rtl_hashes(p/'rtl')
    assert bench.digest(Path(m['verification']['testbench']))==m['verification']['testbench_sha256']
    cfg=dict(control['config'])
    if cfg.get('xdc'):cfg['xdc']=str(p/'constraints.xdc')
    raw=bench.read(p/'result.json')
    assert raw['manifest_sha256']==bench.digest(p/'manifest.json')
    assert all(bench.digest(p/f)==h for f,h in m['files'].items())
    if w.name=='same-rtl-auto-place':
        assert raw['status']=='TIMEOUT' and raw['metrics'] is None
        assert not (p/'completed.marker').exists()
    else:
        raw=import_result(p,w/'rtl',cfg)
        assert raw['metrics']['wns_ns']>ref[0]
        assert ref[1] is None or raw['metrics']['wns_ns']>ref[1]
    rows.append(dict(case=c,arm=w.name,initial_wns_ns=ref[0],initial_whs_ns=first['whs_ns'],ordinary_wns_ns=ref[1],
        status=raw['status'],manifest=raw['manifest_sha256'],result=bench.digest(p/'result.json'),metrics=raw['metrics']))
initial=[r for r in rows if r['arm'].endswith('r02')]
final={r['case']:r for r in rows if r['arm'].startswith('consumer-local-codex-')}
assert len(rows)==14 and len(initial)==len(final)==12
assert sum(r['status']=='PASS' for r in initial)==10
assert sum(r['status']=='PASS' for r in final.values())==11
save(base/'validated-review.json',dict(physical_trials=rows,evaluated_arms={k:r['arm'] for k,r in final.items()}))
print('Verified 13 complete Vivado report sets and 1 unscored placement-control timeout. 12/12 initial setup gains, 10 initial timing passes, 11 after the hold repair.')
