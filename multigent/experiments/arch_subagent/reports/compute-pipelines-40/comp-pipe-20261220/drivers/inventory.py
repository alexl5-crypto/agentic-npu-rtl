"""Freeze the strongest physical no-block reference(s), keep original roles separate."""
from pathlib import Path
from zipfile import ZipFile
import json,hashlib,csv
base=Path(__file__).resolve().parents[1]
repo=Path('/home/alex/arch_subagent_experiments_lego_cohort4_20261220')
study=repo/'multigent/experiments/arch_subagent'
def sha(b):return hashlib.sha256(b).hexdigest()
def write(p,data):p.write_text(json.dumps(data,indent=2)+'\n')
old=set(r['design'] for r in csv.DictReader(open(base.parent/'comp-pipe-repair-20261218/updated-30.csv')))
cases={}
def freeze(case,archives,prompt=None):
    assert case not in old and case not in cases
    dst=base/'controls'/case
    dst.mkdir(exist_ok=True)
    (dst/'request.md').write_bytes((study/'prompts'/(prompt or case)/'request.md').read_bytes())
    all_refs=[]
    for archive in archives:
        ar=study/archive
        with ZipFile(ar) as z:
            for name in z.namelist():
                if not name.endswith('/manifest.json'):continue
                prefix=name[:-len('manifest.json')]
                if prefix+'result.json' not in z.namelist():continue
                r=json.loads(z.read(prefix+'result.json'))
                m=json.loads(z.read(name))
                if 'files' not in m or not m.get('top_module'):continue
                assert sha(z.read(name))==r['manifest_sha256'],name
                missing=[]
                for n,h in {**m['files'],**r.get('reports',{})}.items():
                    if prefix+n not in z.namelist() and n not in m['files']:
                        missing.append(n);continue
                    assert sha(z.read(prefix+n))==h,(case,n)
                t=(r.get('metrics') or {})
                x=t.get('wns_ns') if r['status'] in ('PASS','TIMING_FAILED') else None
                all_refs.append(dict(omitted_reports=missing,archive=archive,archive_sha256=sha(ar.read_bytes()),prefix=prefix,status=r['status'],wns=x,whs=t.get('whs_ns'),part=m['config']['part'],period=m['config']['period_ns']))
    ref=max(all_refs,key=lambda x:x['wns'] if x['wns'] is not None else -1e4)
    with ZipFile(study/ref['archive']) as z:
        pref=ref['prefix']
        m=json.loads(z.read(pref+'manifest.json'))
        for n in list(m['files'])+['manifest.json','result.json','critical_paths.rpt','timing_summary.rpt','route_status.rpt','utilization.rpt','timing.tsv']:
            if pref+n in z.namelist():
                assert (dst/n).resolve().is_relative_to(dst)
                (dst/n).parent.mkdir(exist_ok=True,parents=True)
                (dst/n).write_bytes(z.read(pref+n))
    role='later inspector replay' if case.startswith('b000') else 'best archived no-block'
    if 'histogram' in case:role='invalid arithmetic, correct before ranking'
    if ref['wns'] is None:role='synthesis failure, recovery only'
    cases[case]=dict(role=role,reference_ns=ref['wns'],selected=ref,history=all_refs,top=m['top_module'],request_sha256=sha((dst/'request.md').read_bytes()))
    write(dst/'provenance.json',cases[case])
    print(case,role,ref['wns'],m['top_module'],flush=True)
if __name__=='__main__':
    for batch in [1,2]:
        c=f'b000{batch}-05-tracking'
        freeze(c,[f'reports/accum-readout-refinement-20261208/{c}.zip'])
    freeze('b0002-10-hybrid',['reports/hybrid-physical-followup-20261209/evidence.zip'])
    c='n12-07-histogram16x512'
    freeze(c,[f'reports/novel-metadata-recovery-20261210/meta-r1-{c}.zip'],'novel-discovery-20261210/'+c)
    freeze('toy1-d01-dot64',['data/evidence/toy1-d01-dot64.zip'])
    for name in ['c02-upfront-bundle','c04-upfront-pipeline','c05-upfront-conv','h06-dot128-500mhz','c03-upfront-lookup']:
        freeze(name,[f'data/evidence/{name[:3]}-{a}.zip' for a in ['control','guided']])
    write(base/'references.json',cases)
