from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess
import sys

root=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs')

def pipeline(case):
    folder=sorted((root/case).glob('r[0-9]*'))[-1]
    receipts={'select':'selection-result.json','review':'contract-review.json','generate':'rtl-generation.json'}
    for phase in receipts:
        receipt=folder/receipts[phase]
        if not receipt.is_file():
            with (folder/f'{phase}.log').open('w') as log:
                code=subprocess.run([sys.executable,'-m','multigent.comp_pipe.study',phase,str(folder)],
                                    stdout=log,stderr=subprocess.STDOUT).returncode
            if code:
                return case,folder.name,f'{phase} error'
        result=json.loads(receipt.read_text())
        if result['status'] not in ('READY','APPROVED','RTL_GENERATED'):
            return case,folder.name,result['status']
    return case,folder.name,'RTL_GENERATED'

with ThreadPoolExecutor(max_workers=4) as pool:
    for result in pool.map(pipeline,sys.argv[1:]):
        print(*result,flush=True)
