"""Audit each finalized row independently and assemble one row per design."""
from pathlib import Path
from statistics import median
import csv,json
from campaign import validate,base,refs,bench
rows=list(csv.DictReader((base/'review.csv').open()))
prior=list(csv.DictReader((base.parent/'comp-pipe-repair-20261218/updated-30.csv').open()))
assert len(refs)==10 and len({r['design'] for r in prior}|set(refs))==40
assert all((base/r['folder']/'validated.json').is_file() for r in rows)
assert len(rows)==14
new=[]
for case in refs:
    attempts=[r for r in rows if r['case']==case and r['arm'].startswith('lego-')]
    r=max(attempts,key=lambda x:float(x['wns']))
    w=base/r['folder']
    v=validate(w)
    metrics=v['metrics']
    assert v['area_ok'] and v['status']=='PASS'
    assert r['status']=='PASS' and float(r['wns'])==metrics['wns_ns']>=0 and float(r['whs'])==metrics['whs_ns']>=0
    assert (w/'functional/run.log').read_text().startswith('PASS')
    s=dict(line.split('\t') for line in (w/'physical/timing.tsv').read_text().splitlines())
    assert s['routed_fully']=='1' and s['routing_errors']==s['critical_drc_count']=='0'
    assert r['verdict'] in ['Higher WNS','Recovered route']
    assert not r['retry_threshold'] or float(r['wns'])>float(r['retry_threshold'])
    if r['target']:assert round(float(r['wns'])-float(r['target']),3)==float(r['gain'])>0
    new.append(dict(design=case,cohort='4',control_ns=r['target'],best_block_ns=r['wns'],hold_ns=r['whs'],
        gain_ns=r['gain'],timing_pass=True,block_attempts=len(attempts),outcome=r['verdict'],report=str(w/'physical/timing_summary.rpt')))
gains=[float(r['gain_ns']) for r in new if r['gain_ns']]
out=[dict(design=r['design'],cohort='1-3',control_ns=round(float(r['best_block_ns'])-float(r['gain_vs_stronger_control_ns']),3),
    best_block_ns=r['best_block_ns'],hold_ns=r['hold_ns'],gain_ns=r['gain_vs_stronger_control_ns'],timing_pass=r['timing_pass']=='True',
    block_attempts=r['block_attempts'],outcome='Higher WNS' if float(r['gain_vs_stronger_control_ns'])>0 else 'Review',
    report=r['report']) for r in prior]+new
assert len(out)==40 and len(gains)==8 and sum(r['outcome']=='Higher WNS' for r in out)==38
assert sum(r['timing_pass'] for r in out)==34
with (base/'updated-40.csv').open('w') as f:
    writer=csv.DictWriter(f,fieldnames=out[0].keys())
    writer.writeheader()
    writer.writerows(out)
print('Selected builds',len(new),'paired',len(gains),'median',median(gains),'first-pass',sum(r['arm']=='lego-r01' and r['status']=='PASS' for r in rows),'total timing passes',sum(r['timing_pass'] for r in out))
print('Linked reports present',sum(Path(r['report']).is_file() for r in out))
