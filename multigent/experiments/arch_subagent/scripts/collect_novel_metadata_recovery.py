"""Read-only recovery collection, using the original campaign's shared ledger."""
import argparse
import time

import novel_metadata_recovery as recovery

recovery.configure()
import collect_novel_discovery as collector

collector.ROOT=recovery.ROOT
collector.REPORT=recovery.REPORT
collector.DATA=recovery.STUDY/'data'/recovery.NAME


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--watch',action='store_true')
    p.add_argument('--export',action='store_true')
    args=p.parse_args()
    if args.watch:
        deadline=time.monotonic()+48*3600;previous_finished=-1
        while time.monotonic()<deadline:
            try:
                result=collector.collect()
                finished=sum(not row['worker_live'] for row in result['runs'])
                if finished!=previous_finished:
                    collector.collect(export=True);previous_finished=finished
                if not result['workers_live']:break
            except (OSError,ValueError,AssertionError) as exc:
                recovery.base.save(recovery.ROOT/'collector-error.json',{'at':recovery.base.now(),'error':str(exc)})
            time.sleep(30)
    else:
        result=collector.collect(export=args.export)
        print({'workers_live':result['workers_live'],'complete_four_tuples':result['complete_four_tuples'],
               'recovery_api_calls':result['cohort_api_calls']})
