from pathlib import Path
import csv, json, sys, statistics, collections
from zipfile import ZipFile
sys.path.insert(0, '/home/alex/arch_subagent_experiments')
from multigent.comp_pipe import bench
out = Path(__file__).resolve().parent
root = out.parent
trials = collections.defaultdict(list)
first = {'15':'fixed-source','17':'consumer-local-codex-r02','18':'consumer-local-codex-r01'}
legal = {'PASS','TIMING_FAILED'}
for day in first:
    for f in sorted((root/f'comp-pipe-202612{day}'/'runs').glob('*/*/physical/result.json')):
        r = json.loads(f.read_text())
        c, arm = f.parents[2].name, f.parents[1].name
        assert bench.digest(f.parent/'manifest.json') == r['manifest_sha256'], f
        x = y = None
        if r['status'] in legal:
            assert all(bench.digest(f.parent/fil)==h for fil,h in r['reports'].items()), f
            x,y = r['metrics']['wns_ns'],r['metrics']['whs_ns']
            assert (r['status']=='PASS') == (min(x,y)>=0), f
        trials[c].append(dict(design=c,day=day,variant=arm,status=r['status'],wns_ns=x,whs_ns=y,receipt=str(f)))
rows=[]
def diff(a,b):
    return round(a-b,3) if a is not None and b is not None else None
for c,ts in trials.items():
    day = min(t['day'] for t in ts)
    init = next(t for t in ts if t['variant']==first[day] and t['day']==day)
    best = max((t for t in ts if t['wns_ns'] is not None),key=lambda t:(t['wns_ns'],t['variant'].startswith('r')))
    ar,at,ref = bench.locate(c)
    replay = ar.name.startswith('inspector-')
    with ZipFile(ar) as z:
        measured = [x for n in z.namelist() if n.startswith('synthesis/') and n.endswith('/result.json') and (x:=json.loads(z.read(n))).get('metrics') and x['status'] in legal]
        for score in ref:
            if score is not None:
                assert any(m['metrics']['wns_ns']==score and m['metrics']['whs_ns']>=0 and (score>=0)==(m['status']=='PASS') for m in measured), c
    a,b = ref
    base = max(v for v in ref if v is not None)
    result = best['wns_ns']
    rows.append(dict(design=c, cohort='2026-12-'+day, attempts=len(ts), original_ns=None if replay else a,
       replay_first_ns=a if replay else None, ordinary_ns=None if replay else b, replay_round1_ns=b if replay else None,
       best_reference_ns=base, initial_block_status=init['status'], initial_block_ns=init['wns_ns'],
       best_block_ns=result, hold_ns=best['whs_ns'], best_block_status=best['status'],
       gain_vs_original_ns=None if replay else diff(result,a),gain_vs_round1_ns=diff(result,b),
       gain_vs_best_ns=diff(result,base),variant=best['variant'],report=str(Path(best['receipt']).with_name('timing_summary.rpt')),archive=str(ar)))
def save(name,records):
    with (out/name).open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=records[0]);w.writeheader();w.writerows(records)
save('designs.csv',rows)
save('trials.csv',[t for ts in trials.values() for t in ts])
print(collections.Counter(t['status'] for ts in trials.values() for t in ts))
print('cohort, total, baseline passes, initial passes, final passes')
for d in first:
    group=[r for r in rows if r['cohort'].endswith(d)]
    print(d,len(group),sum(r['original_ns'] is not None and r['original_ns']>=0 for r in group),sum(r['initial_block_status']=='PASS' for r in group),sum(r['best_block_status']=='PASS' for r in group))
print('ref, incl-replays, count, wins, baseline passes, final passes, median gain, initial wins')
summary=[]
for key in ['original_ns','ordinary_ns','best_reference_ns']:
    for inc in [False,True]:
        pairs=[]
        for r in rows:
            if not inc and r['original_ns'] is None: continue
            value=r[key]
            if value is None and inc: value=r[{'original_ns':'replay_first_ns','ordinary_ns':'replay_round1_ns'}[key]]
            if value is not None: pairs.append((r,value))
        delta=[diff(r['best_block_ns'],v) for r,v in pairs]
        stats=[key,inc,len(delta),sum(g>0 for g in delta),sum(v>=0 for r,v in pairs),sum(r['best_block_status']=='PASS' for r,v in pairs),statistics.median(delta),sum(r['initial_block_ns'] is not None and r['initial_block_ns']>v for r,v in pairs)]
        print(*stats)
        summary.append(stats)
print('lower or tied',[(r['design'],r['gain_vs_best_ns']) for r in rows if r['gain_vs_best_ns']<=0])
print('no original',[(r['design'],r['replay_first_ns']) for r in rows if r['original_ns'] is None])
def fmt(x):
    return '—' if x is None else f'{x:+.3f}'
md = ['''# Compute pipeline results across 30 designs

December 18, 2026 · [Design data](designs.csv) · [All physical trials](trials.csv) · [Rebuild the tables](summarize.py)

**23 of 30 designs met timing and all 30 routed.** The unaided first builds had 7 timing passes, 19 routed setup failures and 4 routing failures. The initial block versions passed on 20 designs. Follow-ups closed QKV, attention and affine GEMM. The best block results retained all seven original passes and closed 16 of the 19 routed failures. All four originally unrouted designs still miss setup.

## Matched comparisons

Each row uses the same designs on both sides. Higher worst setup slack (WNS) is better. A timing pass requires a legal route and nonnegative setup and hold slack. The first three rows use the original agent's results alone. The last three include later no-block RTL replays with the accumulator inspector for designs that originally failed routing. The better-round comparison uses the only available result when round one is absent.

| No-block reference | Matched | Initial block version beat reference | Best block version beat reference | Median gain with best blocks (ns) | Timing passes, reference → best blocks |
|---|---:|---:|---:|---:|---:|''']
from decimal import Decimal, ROUND_HALF_UP
for ix,(key,inc,n,wins,before,after,median,initial_wins) in enumerate(summary[i] for i in [0,2,4,1,3,5]):
    label=['First build','After one ordinary optimization','Better available round'][ix%3]
    if inc: label+=' including inspector replays'
    value=Decimal(str(round(median,5))).quantize(Decimal('0.001'),rounding=ROUND_HALF_UP)
    md.append(f'| {label} | {n} | {initial_wins}/{n} | {wins}/{n} | +{value} | {before} → {after} |')
md.append('''
Against the best available no-block result including replays, 14 designs newly met timing and one lost it. Batch 1 stereo fell from +0.022 to −0.253 ns. Trellis also lost slack, from +0.234 to +0.223 ns, and still passed.

## Per-design timing

All values are ns. Each design links to the selected Vivado timing report. For the four original routing failures the two numbered columns show the later inspector replay, marked with an asterisk. An em dash means no measured round one. The gain is relative to the higher of the available no-block scores. Initial block failures without legal timing are labeled by stage. The affine initial version had +0.130 ns setup and failed hold at −0.033 ns.
''')
for d in first:
    part=[r for r in rows if r['cohort'].endswith(d)]
    md.append(f"### December {d} cohort\n\n| Design | No-block 0 | No-block 1 | Initial block | Best block | Hold | Gain | Result | Trials |\n|---|---:|---:|---:|---:|---:|---:|---|---:|")
    for r in part:
        a,b=(fmt(r['original_ns']),fmt(r['ordinary_ns'])) if r['original_ns'] is not None else (fmt(r['replay_first_ns'])+'∗', fmt(r['replay_round1_ns'])+('∗' if r['replay_round1_ns'] is not None else ''))
        i=fmt(r['initial_block_ns']) if r['initial_block_ns'] is not None else {'ROUTING_FAILED':'Route failed','IMPLEMENTATION_FAILED':'Impl. failed'}[r['initial_block_status']]
        status='Pass' if r['best_block_status']=='PASS' else 'Setup miss'
        md.append(f"| [{r['design']}]({r['report']}) | {a} | {b} | {i} | {fmt(r['best_block_ns'])} | {fmt(r['hold_ns'])} | {fmt(r['gain_vs_best_ns'])} | {status} | {r['attempts']} |")
    md.append('')
md.append('''## What these results measure

The 51 Vivado attempts include 30 passing trials, 13 routed timing misses, 5 routing failures, 2 implementation failures and one placement-control timeout. Repeated trials count once per design. The initial versions are the pilot’s fixed-source arm, December 17’s r02 and December 18’s r01. The best column selects the highest legal WNS at the archived clock across all variants, including repair attempts. Failed routes never receive a numeric slack.

These are standalone implementation results. Five pilot workloads reached routed GPT‑5.3-generated RTL and passed, including one with a manual cast fix. The wider study also uses reviewed adapters and local Codex rewrites. Different retry counts, logic fixes and latency changes in some designs limit claims about automation, throughput or the specific contribution of blocks alone.

[Original pilot](../comp-pipe-20261215/STATUS.md) · [December 17 and pilot repairs](../comp-pipe-20261217/FOLLOWUPS.md) · [December 18](../comp-pipe-20261218/RESULTS.md)''')
(out/'README.md').write_text('\n'.join(md)+'\n')
