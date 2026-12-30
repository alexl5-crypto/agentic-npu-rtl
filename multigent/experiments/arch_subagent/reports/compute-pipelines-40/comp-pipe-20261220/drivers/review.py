"""One hourly observation of the queue. Read and independently import all completed bundles."""
from campaign import bench, base, refs, now, candidates, validate, save
from multigent.comp_pipe.timing_rules import paths
import csv,json,re
from pathlib import Path
from collections import Counter
hist='n12-07-histogram16x512'
lookup='c03-upfront-lookup'
corrected={hist,'b0002-05-tracking','b0002-10-hybrid'}
def snapshot(w):
    c=w.parent.name
    p=w/'physical'
    row=dict(case=c,arm=w.name,status='Preparing',wns=None,whs=None,area_ok=None,folder=str(w.relative_to(base)))
    if (w/'driver-error.log').exists():
        row.update(status='Driver error')
    elif (w/'validated.json').exists():
        v=bench.read(w/'validated.json')
        row.update(status=v['status'])
        if v['status'] in ('PASS','TIMING_FAILED'):
            result=validate(w)
            assert result['metrics']==v['metrics'] and result['area_ok']==v['area_ok']
            m=result['metrics']
            row.update(wns=m['wns_ns'],whs=m['whs_ns'],area_ok=v['area_ok'],lut=m['lut'],ff=m['ff'],dsp=m['dsp'],bram=m['bram_tiles'])
            sample=paths((p/'critical_paths.rpt').read_text())
            if sample:row['worst']=sample[0]
    elif (p/'vivado.log').exists():
        s=(p/'vivado.log').read_text(errors='replace')
        phases=re.findall(r'(?m)^Command: (\S+)',s)
        row.update(status=phases[-1] if phases else 'Vivado')
    elif (w/'worker.json').exists():row.update(status='Launching')
    elif (w/'verification.json').exists():row.update(status='Queued')
    return row
def review():
    when=now()
    rows=[snapshot(w) for w in candidates()]
    controls={r['case']:r for r in rows if r['arm']=='control-fixed'}
    def ns(x):return '—' if x is None else f'{x:+.3f}'
    for r in rows:
        c=r['case'];original=refs[c]['reference_ns']
        ref=original if c not in corrected else None
        ctl=controls.get(c)
        if ctl and ctl['wns']!=None and ctl['area_ok'] and ctl['whs']>=0:
            ref=max(ref,ctl['wns']) if ref is not None else ctl['wns']
        isctrl=r['arm']=='control-fixed'
        guard=max([x for x in (ref,original if c!=hist else None) if x is not None],default=None)
        r.update(original=original,target=None if isctrl else ref,retry_threshold=None if isctrl else guard,gain=None,verdict='Pending')
        if isctrl:r['verdict']='Control'
        elif r['wns']!=None:
            if ref!=None:r['gain']=round(r['wns']-ref,3)
            if not r['area_ok'] or r['whs']<0:r['verdict']='Review limits or hold'
            elif c==lookup or (ref is None and ctl and ctl['status']=='IMPLEMENTATION_FAILED'):
                r['verdict']='Recovered route' if r['status']=='PASS' else 'Routed, review setup'
            elif ref is None:r['verdict']='Await matched control'
            elif guard is not None and r['wns']<=guard:r['verdict']='Retry'
            elif r['gain']>0:r['verdict']='Higher WNS' if r['status']=='PASS' else 'Higher WNS, setup open'
            else:r['verdict']='Retry'
        elif r['status'].endswith('FAILED') or r['status'] in ('TIMEOUT','Driver error','REPORT_INCOMPLETE','TOOL_ERROR','PROVENANCE_MISMATCH','STALE_OUTPUT'):
            r['verdict']='Retry'
    md=['# Fourth compute pipeline cohort','',f'Observed {when}. [Experiment](README.md) · [Hourly records](review.jsonl) · [Comparison data](review.csv)','',
      'Setup slack, hold slack and differences are in ns. Each repair has its own row. Higher setup slack is better. Controls are extra measurements, excluded from the ten. For histogram, Batch 2 tracking and hybrid, only a routed corrected design can supply a numerical target. The archived scores for these three are historical. C03 has no numeric reference. The control thresholds for retries are in the CSV.','',
      '| Design | Version | Stage | Archived | Target | Setup | Hold | Difference | Assessment |',
      '|---|---|---|---:|---:|---:|---:|---:|---|']
    for r in rows:
        folder=r['folder']
        files=['physical/critical_paths.rpt','driver-error.log','physical/vivado.log','functional/run.log','guide.txt']
        dest=next((folder+'/'+n for n in files if (base/folder/n).is_file()),folder)
        md.append('| '+' | '.join([f"[{r['case']}]({dest})",r['arm'],r['status'],*[ns(r[k]) for k in ('original','target','wns','whs','gain')],r['verdict']])+' |')
        print(r['case'],r['arm'],r['status'],r['wns'],r['whs'],r['target'],r['verdict'])
    (base/'STATUS.md').write_text('\n'.join(md)+'\n')
    with (base/'review.jsonl').open('a') as f:f.write(json.dumps(dict(time=when,rows=rows))+'\n')
    with (base/'review.csv').open('w') as f:
        wr=csv.DictWriter(f,fieldnames=['case','arm','status','original','target','retry_threshold','wns','whs','gain','area_ok','lut','ff','dsp','bram','verdict','folder'],extrasaction='ignore')
        wr.writeheader();wr.writerows(rows)
    return rows
if __name__=='__main__':review()
