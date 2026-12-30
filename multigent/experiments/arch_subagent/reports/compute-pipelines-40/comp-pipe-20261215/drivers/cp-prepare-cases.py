from pathlib import Path
from zipfile import ZipFile
import json, shutil, sys
from multigent.comp_pipe.bench import locate

lib=Path('multigent/comp_pipe')
root=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs')
prompts=Path('multigent/experiments/arch_subagent/prompts')
cases=json.loads((lib/'benchmark_cases.json').read_text())
for case in sys.argv[1:]:
    expected=cases[case]['components']
    dest=root/case
    old=sorted(dest.glob('r[0-9]*'))
    out=dest/f'r{len(old)+1:02d}'
    out.mkdir(parents=True,exist_ok=False)
    shutil.copy2(next(prompts.glob(f'**/{case}/request.md')),out/'request.md')
    shutil.copy2(lib/'catalog.json',out/'catalog.json')
    shutil.copytree(lib/'rtl',out/'catalog-rtl')
    catalog=out/'catalog.json'
    catalog.write_text(catalog.read_text().replace('"rtl/','"catalog-rtl/'))
    feedback = ('Keep the public calculation and rate. Apply the original STATIC_ONLY requirement to the archived native graph; '
                'this separate experiment adds an independently owned simulation gate after RTL. Never put required functional execution into the frozen native verification profile. '
                'For prebuilt module interfaces use the exact catalog parameter names, not application aliases. Declare the binding in the parent. '
                'Model nonzero-based emitted coordinates as inclusive value domains.')
    if case.startswith('b000'):
        archive, attempt, _ = locate(case)
        with ZipFile(archive) as z:
            m=json.loads(z.read(f'{attempt}/manifest.json'))
            rtl=z.read(f'{attempt}/rtl/{m["top_module"]}.sv').decode()
            external=rtl.split(');',1)[0]+');'
            feedback += (' Preserve this archived external harness declaration for the physical comparison. '
                         'Use the same field layouts, decoded commands and handshake behavior. ' + external)
    if old and (old[-1]/'contract-review.json').exists():
        review=json.loads((old[-1]/'contract-review.json').read_text())
        feedback += ' Correct the prior reviewer findings: ' + json.dumps(review['findings'])
    (out/'experiment.json').write_text(json.dumps(dict(case=case,expected=expected,feedback=feedback),indent=2)+'\n')
    print(out)
