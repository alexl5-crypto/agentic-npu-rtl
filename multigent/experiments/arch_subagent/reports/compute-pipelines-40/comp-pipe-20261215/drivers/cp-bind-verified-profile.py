from pathlib import Path
import json
import sys
from multigent.comp_pipe.bench import read, rtl_hashes
from multigent.comp_pipe.integration import read_catalog, _instances
from multigent.comp_pipe.study import save
from multigent.tools.vivado import digest

root=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs')
for case in sorted(root.iterdir()):
    plans=sorted(case.glob('profile-r*/profile-plan.json'))
    if not plans:
        continue
    p=plans[-1]
    plan=read(p)
    if plan['status']!='MATCH':
        print(case.name,'selection still needs review')
        continue
    rtl=case/'fixed-source/rtl'
    if not rtl.is_dir():
        print(case.name,'awaiting physical queue assembly')
        continue
    catalogue,_=read_catalog(p.parent/'catalog.json')
    assert catalogue['catalog_sha256']==plan['catalog_sha256']
    profiles={e['module']:e for e in catalogue['components']}
    staged=list(rtl.glob('*.sv'))
    files={f.name:f for f in staged}
    owned={profiles[n]['module'] for n in plan['selected']}
    closure=set(owned)
    pending=list(owned)
    while pending:
        comp=pending.pop()
        for dep in profiles[comp]['requires']:
            if dep not in closure:
                pending.append(dep)
                closure.add(dep)
    for name in closure:
        assert digest(files[f'{name}.sv'])==profiles[name]['sha256'], (case.name, name)
    app=[f for f in staged if f.stem not in closure]
    for name in owned:
        assert any(next(_instances(f.read_text(),name), None) for f in app), (case.name,name)
    save(case/'fixed-source'/'architect-profile-binding.json',{
         'model':'gpt-5.3-codex','profile_plan':str(p),'profile_sha256':digest(p),
         'selected':plan['selected'],'immutable_library_closure':sorted(closure),
         'assembly':'Fixed-source adapter bound to the Architect-selected component profile',
         'rtl':rtl_hashes(rtl),
    })
    print(case.name,'bound',flush=True)
