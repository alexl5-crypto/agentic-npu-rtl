from pathlib import Path
import sys,csv,statistics
sys.path.insert(0,'/home/alex/arch_subagent_experiments_lego_repair_20261218')
from multigent.comp_pipe.repair import bench,check
here=Path(__file__).resolve().parent
with (here.parent/'comp-pipe-summary-20261218/designs.csv').open() as f: old=list(csv.DictReader(f))
rows=[]
for r in old:
    c=r['design']
    ref=float(r['best_reference_ns'])
    control=here/'control-checks'/c/'delayed'
    if control.exists():
        m=check(control)
        assert m['status']=='PASS'
        corrected=m['metrics']['wns_ns']
    else:corrected=None
    current=here/'runs'/c/'repair-01'
    prior=float(r['best_block_ns'])
    best=prior
    hold=float(r['hold_ns'])
    status=r['best_block_status']
    report=r['report']
    if current.is_dir():
        resp=check(current)
        assert resp['status']=='PASS' and resp['metrics']['wns_ns']>prior
        best=resp['metrics']['wns_ns']
        hold=resp['metrics']['whs_ns']
        status=resp['status']
        report=str(current/'physical/timing_summary.rpt')
    else:
        result=bench.read(Path(report).with_name('result.json'))
        assert result['reports']['timing_summary.rpt']==bench.digest(Path(report)) and result['metrics']['wns_ns']==prior
    target=max(ref,corrected) if corrected is not None else ref
    rows.append(dict(design=c,reference_type='inspector replay' if r['replay_first_ns'] else 'original',
        archived_best_ns=ref,corrected_no_block_ns=corrected,previous_block_ns=prior,
        new_test=current.is_dir(),best_block_ns=best,hold_ns=hold,
        gain_vs_archive_ns=round(best-ref,3),gain_vs_stronger_control_ns=round(best-target,3),
        timing_pass=status=='PASS',block_attempts=int(r['attempts'])+current.is_dir(),report=report))
assert len(rows)==len(set(r['design'] for r in rows))==30
with (here/'updated-30.csv').open('w',newline='') as f:
    w=csv.DictWriter(f,fieldnames=rows[0]);w.writeheader();w.writerows(rows)
print('Better than stronger control:',sum(r['gain_vs_stronger_control_ns']>0 for r in rows))
print('Timing passes:',sum(r['timing_pass'] for r in rows))
print('Median WNS gain:',statistics.median(r['gain_vs_stronger_control_ns'] for r in rows))
print('Block attempts:',sum(r['block_attempts'] for r in rows))
print('Still open:',[(r['design'],r['best_block_ns']) for r in rows if not r['timing_pass']])
