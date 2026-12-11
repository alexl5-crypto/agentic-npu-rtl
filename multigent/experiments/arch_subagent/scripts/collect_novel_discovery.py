"""Token-free status/tuple collection for the fresh twelve-design cohort."""
from __future__ import annotations
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import sys
import time
import zipfile

import novel_discovery as campaign

ROOT=campaign.ROOT
STUDY=Path(__file__).resolve().parents[1]
REPORT=STUDY/'reports'/campaign.COHORT
DATA=STUDY/'data'/campaign.COHORT


def slots(folder):
    result=[{'round':i,'rtl':None,'ppa':None,'state':'NOT_STARTED'} for i in (0,1)]
    for manifest_file in sorted((folder/'synthesis').glob('*/manifest.json')):
        bundle=manifest_file.parent
        match=re.search(r'-p(\d+)-',bundle.name)
        if not match:raise ValueError('Unrecognized physical attempt '+bundle.name)
        index=int(match[1])
        if index not in (0,1) or result[index]['rtl'] is not None:
            raise ValueError('Ambiguous or extra physical round: '+str(bundle))
        manifest=campaign.read(manifest_file)
        for name,digest in manifest['files'].items():
            if campaign.sha(bundle/name)!=digest:raise ValueError('Manifest input changed: '+name)
        point=result[index]
        point.update(attempt=bundle.name,bundle=str(bundle),manifest_sha256=campaign.sha(manifest_file),
                     rtl={k[4:]:v for k,v in manifest['files'].items() if k.startswith('rtl/')})
        done=campaign.read(bundle/'result.json',{})
        if done:
            if done.get('manifest_sha256')!=point['manifest_sha256']:raise ValueError('Result source mismatch')
            for name,digest in done.get('reports',{}).items():
                if campaign.sha(bundle/name)!=digest:raise ValueError('Report hash mismatch: '+name)
            point['state']=done['status']
            point['result_sha256']=campaign.sha(bundle/'result.json')
            if done['status'] in ('PASS','TIMING_FAILED') and done.get('metrics'):
                point['ppa']=done['metrics']
            else:
                point['failure_diagnostic']=str(bundle/'repair-evidence.json') if (bundle/'repair-evidence.json').exists() else done.get('error')
        else:
            q=campaign.read(bundle/'tool-queue.json',{})
            point['state']=q.get('status','PREPARING')
    return result


def export_finished(folder,record):
    REPORT.mkdir(parents=True,exist_ok=True)
    destination=REPORT/(record['design_id']+'.zip')
    if record.get('worker_live'):return None
    inputs=[]
    for name in ('architecture','rtl','verification','synthesis','patchup','reviews','optimization'):
        for f in (folder/name).rglob('*'):
            if f.is_file() and f.suffix in ('.sv','.v','.svh','.yaml','.json','.rpt','.tcl','.xdc'):
                if not any(p in ('__pycache__','obj') for p in f.relative_to(folder).parts):inputs.append(f)
    for name in ('request.md','spec.json','run-config.json','constraints.xdc','launch.json','completion.json','worker-error.json',
                 'state/seed.json','state/latest.json','reports/final.json'):
        if (folder/name).exists():inputs.append(folder/name)
    for f in (folder/'synthesis').glob('*/vivado.log'):inputs.append(f)
    hashes={}
    with zipfile.ZipFile(destination,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as z:
        for f in sorted(set(inputs)):
            data=f.read_bytes();key=str(f.relative_to(folder))
            z.writestr(key,data);hashes[key]=hashlib.sha256(data).hexdigest()
        z.writestr('EVIDENCE-INDEX.json',json.dumps(hashes,indent=2)+'\n')
    return {'path':str(destination.relative_to(STUDY)),'sha256':campaign.sha(destination),'files':len(hashes)}


def collect(export=False,final_exports=True):
    manifest=campaign.read(ROOT/'manifest.json')
    rows=[]
    for entry in manifest['runs']:
        folder=Path(entry['root']);completion=campaign.read(folder/'completion.json',{})
        state=campaign.read(folder/'state/latest.json',{})
        phase=campaign.read(folder/'worker-phase.json',{})
        events_file=folder/'state/events.jsonl'
        events=[]
        if events_file.exists():
            for line in events_file.read_text().splitlines():
                try:events.append(json.loads(line))
                except ValueError:pass  # An active writer may be finishing a line.
        live=bool(entry.get('pid') and campaign.identity(entry['pid'])==entry.get('pid_birth'))
        review=campaign.read(folder/'reviews/pending.json',{})
        waiting_review=bool(review and not Path(review['receipt']).exists())
        record={'design_id':entry['run_id'],'parent_design_id':entry.get('parent_design_id'),
                'cohort':campaign.COHORT,'model':'gpt-5.3-codex',
                'worker_live':live,'status':completion.get('status') or
                  ('AWAITING_INDEPENDENT_REVIEW' if waiting_review else phase.get('status')) or entry['status'],
                'stage':events[-1].get('stage') if events else
                    (state.get('history',[])[-1].get('stage') if state.get('history') else None),
                'ppa_iteration':state.get('ppa_iteration',0),'functional_verification':'NOT_RUN',
                'prompt_sha256':entry['prompt_sha256'],'constraints_sha256':entry['xdc_sha256'],
                'errors':completion.get('error') or campaign.read(folder/'worker-error.json') or state.get('errors'),
                'frontend_diagnostics':[h['validation_error'] for h in state.get('history',[]) if h.get('validation_error')],
                'draft_rtl':{str(f.relative_to(folder/'rtl')):campaign.sha(f) for f in sorted((folder/'rtl').rglob('*.sv'))},
                'artifact_root':str(folder),'rounds':slots(folder)}
        if not live and not completion:
            record['status']='WORKER_EXITED_WITHOUT_COMPLETION' if entry['status']=='LAUNCHED' else entry['status']
        record['complete_four_tuple']=all(p['rtl'] and p['ppa'] for p in record['rounds'])
        record['two_implementation_results']=all(p.get('result_sha256') for p in record['rounds'])
        if export:
            previous=campaign.read(DATA/entry['run_id']/'summary.json',{})
            if not live and entry['status']=='LAUNCHED' and final_exports:
                evidence=previous.get('evidence')
                if evidence and (not (STUDY/evidence['path']).exists() or campaign.sha(STUDY/evidence['path'])!=evidence['sha256']):
                    evidence=None
                record['evidence']=evidence or export_finished(folder,record)
            campaign.save(DATA/entry['run_id']/'summary.json',record)
        rows.append(record)
    # This accounting module is standard-library-only. Load it directly so the
    # read-only collector does not initialize the API package or load credentials.
    accounting=campaign.load('novel_discovery_accounting',ROOT/'runtime/multigent/campaign_budget.py')
    budget=accounting.summary(campaign.BUDGET_DB)
    ids={entry['run_id'] for entry in manifest['runs']}
    cohort_calls=sum(r['calls'] for r in budget['runs'] if r['run_id'] in ids)
    cohort_estimate=sum(r['estimate_nanos'] for r in budget['runs'] if r['run_id'] in ids)
    result={'updated_at':datetime.now(timezone.utc).isoformat(),'cohort':campaign.COHORT,'runs':rows,
            'complete_four_tuples':sum(bool(x['complete_four_tuple']) for x in rows),
            'two_implementation_results':sum(bool(x['two_implementation_results']) for x in rows),
            'workers_live':sum(x['worker_live'] for x in rows),'api_budget':budget,
            'cohort_api_calls':cohort_calls,'cohort_api_estimate_nanos':cohort_estimate}
    campaign.save(ROOT/'status.json',result)
    lines=[f'# {campaign.COHORT}: {len(rows)}-run status','',f"Updated {result['updated_at']} (UTC).",'',
           '| Design | Worker/status | Stage | RTL0 | PPA0 | RTL1 | PPA1 |',
           '|---|---|---|---|---|---|---|']
    def point(p):
        return 'ready: '+str(p['ppa']['wns_ns'])+' ns' if p['ppa'] else p['state']
    for row in rows:
        a,b=row['rounds']
        lines.append(f"| {row['design_id']} | {row['status']} | {row['stage'] or 'waiting'} | {'ready' if a['rtl'] else '—'} | {point(a)} | {'ready' if b['rtl'] else '—'} | {point(b)} |")
    lines+=['',f"Complete four-tuples: **{result['complete_four_tuples']}/{len(rows)}**. Two finished implementation attempts: **{result['two_implementation_results']}/{len(rows)}**.",
            f"Workers live (including slot waits): {result['workers_live']}. Cohort API calls: {cohort_calls}, estimate ${cohort_estimate/1e9:.3f}. Shared cap $30; total ledger estimate ${budget['estimated_nanos']/1e9:.3f}.",
            '','All functional verification is NOT_RUN. Failed routes retain diagnostics and null PPA; pending slots are not complete results.',
            'The local monitor makes no API calls. Arithmetic correctness and public latency/throughput remain unverified.']
    (ROOT/'STATUS.md').write_text('\n'.join(lines)+'\n')
    if export:
        REPORT.mkdir(exist_ok=True)
        (REPORT/'STATUS.md').write_text('\n'.join(lines)+'\n')
        campaign.save(REPORT/'status.json',result)
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--export',action='store_true')
    parser.add_argument('--watch',action='store_true')
    args=parser.parse_args()
    if args.watch:
        deadline=time.monotonic()+48*3600;previous_finished=-1
        while time.monotonic()<deadline:
            try:
                result=collect()
                finished=sum(not r['worker_live'] for r in result['runs'])
                if finished!=previous_finished:
                    collect(export=True);previous_finished=finished
                if not result['workers_live']:break
            except (OSError,ValueError,AssertionError) as exc:
                campaign.save(ROOT/'collector-error.json',{'at':campaign.now(),'error':str(exc)})
            time.sleep(30)
    else:
        result=collect(args.export)
        print(json.dumps({k:result[k] for k in ('workers_live','complete_four_tuples','two_implementation_results')}))
