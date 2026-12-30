"""On-demand check of each physical run. No background API or EDA calls."""
from pathlib import Path
from hashlib import sha256
from datetime import datetime
from zoneinfo import ZoneInfo
import json, re
base=Path(__file__).resolve().parents[1]
now=datetime.now(ZoneInfo("America/Chicago"))
def read(p):
    return json.loads(p.read_text())
def digest(p):
    return sha256(p.read_bytes()).hexdigest()
def fmt(x):
    return '—' if x is None else f'{x:+.3f}'
def review(w):
    p=w/'physical'
    a=read(w/'comparison.json')['first_unaided_wns_ns']
    x=h=None
    verdict='Pending'
    if (p/'result.json').is_file():
        r=read(p/'result.json')
        state=r['status']
        if state in ('PASS','TIMING_FAILED'):
            assert r['manifest_sha256']==digest(p/'manifest.json')
            for fn in ('route_status.rpt','timing_summary.rpt','critical_paths.rpt'):
                assert digest(p/fn)==r['reports'][fn],w
            assert re.search(r'nets with routing errors[. ]+:\s*0\s*:',(p/'route_status.rpt').read_text()),w
            x=r['metrics']['wns_ns']
            h=r['metrics']['whs_ns']
            verdict='Review setup' if x<=a else 'Review hold' if h<0 else 'Improved'
        else: verdict='Review failure'
    elif (w/'driver-error.log').exists():
        state='Driver error'
        verdict='Review failure'
    elif (p/'vivado.log').exists():
        cmds=re.findall(r'^Command: (synth_design|opt_design|place_design|phys_opt_design|route_design)\b',(p/'vivado.log').read_text(errors='replace'),re.M)
        state={'synth_design':'Synthesis','opt_design':'Optimization','place_design':'Placement','phys_opt_design':'Physical optimization','route_design':'Routing or reports'}.get(cmds[-1] if cmds else None, 'Starting')
    else: state='Queued' if (w/'release.json').exists() else 'Preparing'
    return dict(case=w.parent.name,arm=w.name,status=state,first=a,wns=x,whs=h,delta=round(x-a,3) if x is not None else None,review=verdict)
rows=[review(f.parent) for f in sorted(base.glob('runs/*/*/comparison.json'))]
stamp=now.strftime('%Y-%m-%d %H:%M:%S %Z')
lines=['# Iteration-zero comparisons', '',f'Checked {stamp}. All slack values are in ns. Higher is better. A setup gain can coexist with a hold failure. A failed route has no score. The QKV same-RTL trial is a placement control. Only r02 counts toward the initial 12-design agent cohort. Later revisions are separate trials.','',
       '[Batch description](README.md) · [Corrective trials](FOLLOWUPS.md)','',
       '| Design | Trial | Status | First setup | New setup | Change | New hold | Finding |',
       '|---|---|---|---:|---:|---:|---:|---|']
for r in rows:
    c=r['case']; arm=r['arm']
    lines.append('| '+' | '.join([c,f'[{arm}](runs/{c}/{arm}/physical)',r['status'],*[fmt(r[k]) for k in ('first','wns','delta','whs')],r['review']])+' |')
(base/'REVIEW.md').write_text('\n'.join(lines)+'\n')
with (base/'review.jsonl').open('a') as f:
    f.write(json.dumps(dict(checked=stamp,runs=rows))+'\n')
print(stamp)
for r in rows:
    print(r['case'],r['arm'],r['status'],fmt(r['wns']),fmt(r['whs']),fmt(r['delta']),r['review'])
