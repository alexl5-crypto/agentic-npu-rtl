from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import json, shutil, subprocess, sys
repo=Path.cwd()
root=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs')
lib=repo/'multigent/comp_pipe'
cases=json.loads((lib/'benchmark_cases.json').read_text())
prompts=repo/'multigent/experiments/arch_subagent/prompts'
evidence={
 'toy1-d04-argmax64':'300 MHz. Both routes pass. Final winner or FIFO count drives a global tree clock enable with 1,160 loads. Comparator levels are already registered.',
 'n12-04-compact32':'400 MHz. All ten worst paths run from the input keep mask through local rank and global dynamic placement to the packed data register.',
 'n12-02-image-window3x3':'400 MHz. All worst paths run from the column address through line buffers and nine-pixel summation to the output. Frame deadline 1,100 cycles.',
 'n12-10-byte-rle8':'350 MHz. Worst path runs from byte count or carried run through byte transitions, a serial simulation loop, combinational pair packing and FIFO write. The old design fails partial finals.',
 'n12-11-csr-spmv32x256':'300 MHz. Path runs from row end through lane address, nonzero-column lookup, dependent vector lookup, multiply and row accumulation.',
 'b0001-01-qkv':'250 MHz. Each PE accumulator has a broad combinational index mux into a central result register. Keep local banks and all concurrent engines. Directed checks also caught missing operand skew.',
 'b0001-06-gru':'250 MHz. Routed BRAM-to-product input net crosses SLRs and drives 1,440 sinks. Row products and partial-sum tree already exist.',
 'b0002-07-lstm':'275 MHz. The new worst path is shared vector BRAM feeding the first product with a 960-sink wire. Four independent projection engines.',
 'b0001-09-two-tower':'225 MHz. The first product stage is already isolated, but the vector BRAM to DSP-operand stage has a 1,920-sink net and zero intervening logic.',
 'b0001-02-attention':'300 MHz. Worst path is busy/load acceptance to distant BRAM write enables. The common loader supplies control and data as an atomic pair before independent starts.',
}
def run(case):
    folder=root/case/'profile-r01'
    folder.mkdir(parents=True,exist_ok=False)
    shutil.copy2(next(prompts.glob(f'**/{case}/request.md')),folder/'request.md')
    shutil.copytree(lib/'rtl',folder/'catalog-rtl')
    (folder/'catalog.json').write_text((lib/'catalog.json').read_text().replace('"rtl/','"catalog-rtl/'))
    (folder/'experiment.json').write_text(json.dumps({
        'case':case,'expected':cases[case]['components'],'timing_evidence':evidence[case],
    })+'\n')
    with (folder/'choose.log').open('w') as out:
        proc=subprocess.run([sys.executable,'-m','multigent.comp_pipe.study','choose',str(folder)],stdout=out,stderr=subprocess.STDOUT)
    if proc.returncode:
        print(case,'PICK_ERROR',flush=True)
    else:
        p=json.loads((folder/'profile-plan.json').read_text())
        print(case,p['status'],p['selected'],flush=True)
with ThreadPoolExecutor(max_workers=4) as pool:
    list(pool.map(run,sys.argv[1:] or cases))
