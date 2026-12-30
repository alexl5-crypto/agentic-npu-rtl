from campaign import base, bench, save, check, all_jobs, refs, now
from pathlib import Path
import json,re
from statistics import median
d=bench.read(base/'validated-review.json')
trials=d['runs']
assert len(trials)==len(all_jobs())==14 and len({x['case'] for x in trials})==10
final={}
for r in trials:
    c=r['case']
    w=base/'runs'/c/('consumer-local-codex-'+r['revision'])
    p=w/'physical'
    ret=bench.read(p/'result.json')
    assert ret['status']==r['status'] and ret['manifest_sha256']==r['manifest']==bench.digest(p/'manifest.json')
    assert bench.read(w/'physical-result.json')==ret
    assert check(w)['status']=='PASS'
    if r['status'] in ('PASS','TIMING_FAILED'):
        assert r['verdict']=='Improved' and r['whs']>=0
        assert re.search(r'nets with routing errors[. ]+:\s*0\s*:',(p/'route_status.rpt').read_text())
        assert len(ret['reports'])==7
        assert all(bench.digest(p/n)==hash_ for n,hash_ in ret['reports'].items())
        assert r['metrics']['critical_drc_count']==0
        if 'stereo' in c:assert r['metrics']['dsp']==4480
        final[c]=r
    else:
        assert ret['metrics'] is None and c.endswith('-stereo')
        if r['status']=='ROUTING_FAILED':
            assert re.search(r'nets with resource conflicts[. ]+:\s*[1-9]',(p/'route_status.rpt').read_text())
        else:
            assert r['status']=='IMPLEMENTATION_FAILED' and 'global congestion level is 7' in (p/'vivado.log').read_text()
assert len(final)==10
assert len([x for x in trials if x['revision']=='r01' and x['verdict']=='Improved'])==8
assert sum(r['status']=='PASS' for r in final.values())==6
assert sum(r['reference']>=0 for r in final.values())==5
assert sum(r['ordinary']!=None for r in final.values())==8
assert sum(r['ordinary']!=None and r['wns']>r['ordinary'] for r in final.values())==6
def fmt(x):return '—' if x is None else f'{x:+.3f}'
lines=['# Ten more compute-pipeline designs on the U280','',f'Final review on {now()}. All 14 physical trials ended. All 10 workloads now have a legal route and higher worst setup slack than their first routed reference. **Six pass setup and hold, up from five.** Batch 2 beamforming is the new timing pass. It moved from −11.311 ns to +0.037 ns at 300 MHz.','',
'Eight first attempts improved. Both stereo builds required two corrections each. All attempts used automatic placement at the archived target. No timing exceptions were added. Each timing value below comes from a legal Vivado route. The comparisons measure past and present implementations, including changes to correctness and latency.','',
'## One row per workload','',
'All slack values are ns. Positive change means an improvement. The first reference is the original iteration zero for seven cases. A star identifies the three first legal inspector replays, because the corresponding unaided builds did not route. These three recovered routes and also improved over those earlier legal replays.','',
'| Workload | MHz | First | Ordinary round 1 | Revision | Setup | Hold | Δ vs first | Δ vs round 1 | Timing |',
'|---|---:|---:|---:|---|---:|---:|---:|---:|---|']
for c in refs:
    r=final[c]
    p=Path('runs')/c/('consumer-local-codex-'+r['revision'])
    clock=round(1000/bench.read(base/p/'physical/manifest.json')['config']['period_ns'])
    against_other=None if r['ordinary'] is None else r['wns']-r['ordinary']
    vals=[f'[{c}]({p}/guide.txt)',str(clock),fmt(r['reference'])+('∗' if r['source']!='original' else ''),fmt(r['ordinary']),f"[{r['revision']}]({p}/physical/timing_summary.rpt)",fmt(r['wns']),fmt(r['whs']),fmt(r['delta']),fmt(against_other),'Pass' if r['status']=='PASS' else 'Setup miss']
    lines.append('| '+' | '.join(vals)+' |')
lines+=[
'','Six of eight designs with an ordinary round-one score beat it. The trellis trailed by 0.011 ns and batch 1 stereo by 0.275 ns. The latter passed at +0.022 ns in the earlier ordinary round. This experiment therefore does not show uniformly better results than ordinary optimization. Dot96 and FIR reported hold slack of 0.000 ns at report precision.','',
'## What changed','',
'- Dot96 and FIR reserved space for each reply before accepting work, removing downstream stalls from the multiply and add pipelines. The sorter separated comparison from data exchange and sustained a full batch per cycle at the 32-cycle latency bound. CRC separated the pipelined data transform from its recurring state update. Trellis kept the entire 64-state recurrence on a single edge and queued output snapshots.',
'- Both beamformers use registered multiplication, a four-level reduction and separate complex combination logic. The batch 1 build still misses the 300 MHz target by 0.109 ns. The final FFN paths now involve accumulator clear distribution.',
'- Both stereo designs first used 8,960 DSPs where 4,480 were intended. Fusing the MACs fixed the resource count. The next trial still failed routing. A registered spatial readout using four adjacent accumulators per leaf then routed both designs. This trades more registers and longer scalar reads for legal routing. The compute schedules remain 163 and 192 clocks.',
'','[Per-trial results](REVIEW.md) · [Physical diagnosis, tradeoffs and failed attempts](FOLLOWUPS.md) · [Simulation checks and methodology](README.md) · [Verified metrics](validated-review.json)',
'','The new RTL was assembled by local Codex agents and checked with independent top-level simulations. The baseline archives had static verification. These are standalone Vivado results, with different numbers of attempts per case. They do not establish board throughput, functional equivalence or an autonomous GPT-5.3 success rate.']
(base/'RESULTS.md').write_text('\n'.join(lines)+'\n')
save(base/'review-complete',dict(checked=now(),physical_attempts=14,designs=10,legal_routes=len(final),improved=len(final),timing_passes=6,beats_ordinary=6,available_ordinary=8))
print('Checked all 14 trials and 10 fully routed report bundles.')
