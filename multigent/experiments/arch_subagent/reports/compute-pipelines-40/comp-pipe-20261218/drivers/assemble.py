from pathlib import Path
import json,shutil
base=Path(__file__).resolve().parents[1]
lib=Path('/home/alex/arch_subagent_experiments/multigent/comp_pipe')
names=list(json.loads((base/'references.json').read_text()))
def assemble(i, test, modules, guide, body, revision=1):
    c=names[i]
    w=base/'runs'/c/f'consumer-local-codex-r{revision:02d}'
    w.mkdir(exist_ok=True,parents=True)
    assert not (w/'verification.json').exists()
    rtl=w/'rtl'; rtl.mkdir(exist_ok=True)
    ctrl=base/'controls'/c
    shutil.copy2(ctrl/'request.md',w/'request.md')
    header=(ctrl/'rtl/compute_top.sv').read_text().split(');',1)[0]+');\n'
    (rtl/'compute_top.sv').write_text(header+body+'\nendmodule\n')
    for name in modules:shutil.copy2(lib/'rtl'/f'{name}.sv',rtl)
    (w/'experiment.json').write_text(json.dumps(dict(case=c,arm=w.name,testbench=test,components=modules,author="Local Codex",placement="automatic",scope="Independent full-size top-level simulation, archived physical target and constraints"),indent=2)+'\n')
    (w/'guide.txt').write_text(guide.strip()+'\n')
    return w
