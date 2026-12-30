"""Collect the ten original workloads, counting each once and checking source hashes."""
from pathlib import Path
from zipfile import ZipFile
import hashlib, json
from decimal import Decimal

HERE = Path(__file__).resolve().parent
STUDY = HERE.parents[1] / 'multigent/experiments/arch_subagent'
DATA = Path('/home/alex/Documents/ppa-guidance-study-20261201')
PILOT, RERUN = (DATA / ('comp-pipe-202612'+n) / 'runs' for n in ('15','17'))
CASES = [
    ('Byte RLE', 'n12-10-byte-rle8','r01'),
    ('CSR SpMV', 'n12-11-csr-spmv32x256','fixed-source'),
    ('Stable compaction', 'n12-04-compact32','r02'),
    ('Image window', 'n12-02-image-window3x3','r03'),
    ('Attention', 'b0001-02-attention','consumer-local-codex-r02'),
    ('Two-tower', 'b0001-09-two-tower','lut-reduction'),
    ('QKV projection', 'b0001-01-qkv','consumer-local-codex-r02'),
    ('Argmax64', 'toy1-d04-argmax64','r03'),
    ('LSTM', 'b0002-07-lstm','fixed-source'),
    ('GRU', 'b0001-06-gru','consumer-local-codex-r01')
]
def read(f):
    return json.loads(f.read_text())
def digest(f):
    return hashlib.sha256(f.read_bytes()).hexdigest()
def collect():
    assert {x[1] for x in CASES}=={p.name for p in PILOT.iterdir() if p.is_dir()}
    rows=[]
    for label,case,arm in CASES:
        w = (RERUN if arm=='consumer-local-codex-r02' else PILOT)/case/arm
        p=w/'physical'
        r=read(p/'result.json')
        m=read(p/'manifest.json')
        assert digest(p/'manifest.json')==r['manifest_sha256']
        assert all(digest(p/f)==h for f,h in r['reports'].items())
        assert all(digest(p/f)==h for f,h in m['files'].items())
        assert r['status'] in {'PASS','TIMING_FAILED'}
        assert read(w/'verification.json')['status']=='PASS'
        comp=read(w/'comparison.json')
        with ZipFile(comp['control_archive']) as z:
            a=comp['control_attempt']
            ctrl=json.loads(z.read(a+'/manifest.json'))
            ref=json.loads(z.read(a+'/result.json'))['metrics']
            assert ctrl['config']['part']==m['config']['part'] and ctrl['config']['period_ns']==m['config']['period_ns']
            assert ctrl['files'].get('constraints.xdc')==m['files'].get('constraints.xdc')
        before=comp.get('first_unaided_wns_ns',ref['wns_ns'])
        if before is not None:
            assert ref['wns_ns']==before and ref['whs_ns']>=0
        else:
            assert case=='b0001-06-gru' and read(STUDY/'data/trajectories/b0001-06-gru.json')['rounds'][0]['ppa'] is None
        mtr=r['metrics']
        gain=None if before is None else float(Decimal(str(mtr['wns_ns']))-Decimal(str(before)))
        assert gain is None or gain>0
        assert (r['status']=='PASS')==(min(mtr['whs_ns'],mtr['wns_ns'])>=0)
        initial=read(PILOT/case/'fixed-source/physical/result.json')['status']
        rows.append(dict(workload=label,case=case,mhz=round(1000/m['config']['period_ns']),
            original_ns=before,standard_round_ns=comp['historical_wns_ns'][1] if before is not None else None,
            initial_pipeline_status=initial,best_ns=mtr['wns_ns'],gain_ns=gain,hold_ns=mtr['whs_ns'],
            status=r['status'],trial=arm,report=str(p/'timing_summary.rpt'),baseline_archive=comp['control_archive'],
            original_attempt=comp['control_attempt'] if before is not None else None))
    assert sum((x['original_ns'] or -1)>0 for x in rows)==1
    assert sum(x['initial_pipeline_status']=='PASS' for x in rows)==6
    assert sum(x['status']=='PASS' for x in rows)==8
    assert sum(x['gain_ns'] is not None for x in rows)==9
    (HERE/'measurements.json').write_text(json.dumps(rows,indent=2)+'\n')
    return rows
if __name__=='__main__':
    for r in collect():
        print(r['workload'], r['original_ns'], r['best_ns'], r['gain_ns'], r['status'])
