"""Run one on-demand integrity and performance check, without model calls."""
from campaign import base, bench, all_jobs, get_status, refs, now, save, check, stereo_check, needs_stereo_check
from multigent.tools.vivado import import_result
from pathlib import Path
from zipfile import ZipFile
import json,re,sys,time
def digest(f):return bench.digest(f)
def validate(w):
    v=check(w)
    c=w.parent.name
    p=w/'physical'
    orig=bench.read(base/'controls'/c/'manifest.json')
    m=bench.read(p/'manifest.json')
    r=bench.read(w/'release.json')
    for key,fn in [('manifest','physical/manifest.json'),('receipt','verification.json'),('rule','rule.md'),('experiment','experiment.json')]:
        assert r[key]==digest(w/fn),w
    assert orig['config']==m['config'] and orig['top_module']==m['top_module']
    assert v==m['verification'] and v['rtl']==bench.rtl_hashes(p/'rtl')
    assert all(digest(p/f)==h for f,h in m['files'].items())
    assert 'PASS' in (w/'functional/run.log').read_text()
    assert orig['files'].get('constraints.xdc')==m['files'].get('constraints.xdc')
    a,attempt,ref=bench.locate(c)
    assert refs[c]==ref
    with ZipFile(a) as z:
        assert orig==json.loads(z.read(attempt+'/manifest.json'))
        assert json.loads(z.read(attempt+'/result.json'))['metrics']['wns_ns']==ref[0]
        orig_tcl=z.read(attempt+'/run.tcl').decode()
        strip=lambda s:re.sub(r'^read_verilog -sv [^\n]*\n','',s,flags=re.M)
        target_tcl=(p/'run.tcl').read_text()
        if needs_stereo_check(w):
            assert target_tcl.count(stereo_check+'opt_design\n')==1
            target_tcl=target_tcl.replace(stereo_check,'')
        assert strip(orig_tcl)==strip(target_tcl),w
        assert bench.read(w/'comparison.json')['treatment_manifest_sha256']==digest(p/'manifest.json')
    row=dict(case=c,revision=w.name[-3:],reference=ref[0],ordinary=ref[1],source='inspector replay' if c.endswith(('stereo','gated-ffn')) else 'original',manifest=r['manifest'],simulation=(w/'functional/run.log').read_text().splitlines()[0])
    if '--inputs' in sys.argv:return row
    status,_=get_status(w)
    row.update(status=status)
    if status in ['PASS','TIMING_FAILED']:
        config=dict(orig['config'])
        if config.get('xdc'):config['xdc']=str(p/'constraints.xdc')
        ret=import_result(p,w/'rtl',config)
        metrics=ret['metrics']
        delta=round(metrics['wns_ns']-ref[0],3)
        problems=[]
        if delta<=0:problems.append('setup')
        if metrics['whs_ns']<0:problems.append('hold')
        for key,limits in config.get('ppa_requirements',{}).items():
            if not isinstance(limits,dict):continue
            if key in metrics and metrics[key]>limits.get('max',float('inf')):problems.append(key)
        row.update(wns=metrics['wns_ns'],whs=metrics['whs_ns'],delta=delta,metrics=metrics,verdict='Review '+','.join(problems) if problems else 'Improved')
    elif (p/'result.json').exists() or (w/'driver-error.log').exists():row.update(verdict='Review failure')
    else:
        row.update(verdict='Pending')
        if (p/'vivado.log').exists():
            log=p/'vivado.log'
            lines=log.read_text(errors='replace').splitlines()
            row.update(age_minutes=round((time.time()-log.stat().st_mtime)/60,1),last=[x[:124] for x in lines if x.startswith(('Phase ', 'ERROR:', ' Number of Nodes with overlaps','WARNING: [Route 35-447'))][-2:])
    return row
def fmt(x):return '—' if x is None else f'{x:+.3f}'
rows=[validate(w) for w in all_jobs() if (w/'release.json').exists()]
assert len({r['case'] for r in rows})==10
stamp=now()
if '--inputs' in sys.argv:
    save(base/'verified-inputs.json',dict(checked=stamp,inputs=rows))
    print(stamp,'Verified',len(rows),'source, test, archived Tcl, clock and configuration matches')
    sys.exit()
save(base/'validated-review.json',dict(checked=stamp,runs=rows))
with (base/'review.jsonl').open('a') as f:f.write(json.dumps(dict(checked=stamp,runs=rows))+'\n')
print(stamp)
lines=['# Third cohort · routed comparisons','',f'Checked {stamp}. Values are ns. Higher setup and hold margins are better. First means the original report for seven designs and the first routed inspector replay for FFN and both stereo cases. An improved setup score can remain below zero. [Methods and follow-ups](README.md) · [Source-bound measurements](validated-review.json)','',
       '| Design | Trial | Status | First | Ordinary 1 | New setup | Hold | Change | Decision |','|---|---|---|---:|---:|---:|---:|---:|---|']
for r in rows:
    c=r['case']; rev=r['revision']
    vals=[c,rev,r['status'],*[fmt(r.get(k)) for k in ['reference','ordinary','wns','whs','delta']],r['verdict']]
    print(*vals, r.get('age_minutes',''), ' '.join(r.get('last',[]))[-165:])
    vals[1]=f'[{rev}](runs/{c}/consumer-local-codex-{rev}/physical)'
    if r['source']!='original':vals[3]+='∗'
    lines.append('| '+' | '.join(vals)+' |')
(base/'REVIEW.md').write_text('\n'.join(lines)+'\n')
