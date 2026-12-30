"""Reap the first full-native candidate per case once architecture and RTL are ready."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import json, os, subprocess, sys, time

root=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs')
verilator=Path('/home/alex/agentic-npu-rtl-team-20261120/.venv/lib/python3.12/site-packages/verilator')
cases=sys.argv[1:] or ['n12-11-csr-spmv32x256','b0001-01-qkv','b0001-02-attention','b0001-06-gru','b0002-07-lstm','b0001-09-two-tower']
def build(case):
    end=time.monotonic()+2700
    folder=root/case/'r02'
    receipt=folder/'rtl-generation.json'
    while not receipt.exists():
        for phase, done in [('select','selection-result.json'),('review','contract-review.json'),('generate','rtl-generation.json')]:
            log=folder/f'{phase}.log'
            if not (folder/done).exists() and log.exists() and 'Traceback' in log.read_text():
                print(case,'awaiting recovery from',phase,flush=True)
                return
        review=folder/'contract-review.json'
        if review.is_file() and json.loads(review.read_text())['status']=='REVISION_REQUIRED':
            print(case,'awaiting a reviewed architecture revision',flush=True)
            return
        if time.monotonic()>end:
            print(case,'generation pending',flush=True)
            return
        time.sleep(30)
    if json.loads(receipt.read_text())['status']!='RTL_GENERATED':
        print(case,'generation did not yield an RTL candidate',flush=True)
        return
    env=dict(os.environ,VERILATOR_ROOT=str(verilator))
    stages=[
        ('integration',['--architecture-dir',str(folder/'architecture'),'--rtl-dir',str(folder/'rtl'),
                        '--verilator',str(verilator/'bin/verilator')]),
        ('bench',['verify',str(folder)]),('bench',['prepare',str(folder)]),('bench',['implement',str(folder)]),
    ]
    for module,args in stages:
        stem='elaboration' if module=='integration' else args[0]
        with (folder/f'{stem}.log').open('w') as log:
            step=subprocess.run([sys.executable,'-m',f'multigent.comp_pipe.{module}',*args],
                                env=env,stdout=log,stderr=subprocess.STDOUT)
        if step.returncode:
            print(case,stem,'FAILED',flush=True)
            return
    print(case,'COMPLETE',flush=True)
with ThreadPoolExecutor(max_workers=6) as pool:
    list(pool.map(build,cases))
