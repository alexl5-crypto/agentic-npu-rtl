"""One manual hourly review. Re-import finished bundles and identify trials needing attention."""
from datetime import datetime
from pathlib import Path
import json, sys
sys.path.insert(0,'/home/alex/arch_subagent_experiments_lego_repair_20261218')
from multigent.comp_pipe.repair import bench,check,paths
base=Path(__file__).resolve().parent
now=datetime.now().astimezone().isoformat(timespec='seconds')
stereo='b0001-04-stereo'
trellis='n12-08-trellis-acs64'
refs={stereo:0.022,trellis:0.234}
control=base/'control-checks'/stereo/'delayed'
summary=[]
def inspect(w,role):
    p=w/'physical'
    case=w.parent.name
    row={'case':case,'role':role,'version':w.name,'dir':str(w.relative_to(base)),'time':now}
    if (w/'driver-error.log').exists():row.update(status='Driver error')
    elif (p/'result.json').is_file():
        status=bench.read(p/'result.json')['status']
        row.update(status=status)
        if status in ['PASS','TIMING_FAILED']:
            r=check(w)
            m=r['metrics']
            config=bench.read(p/'manifest.json')['config']
            assert config==bench.read(base/'controls'/case/'manifest.json')['config']
            assert bench.digest(w/'request.md')==bench.digest(base/'controls'/case/'request.md')
            assert all(m[k]<=v['max'] for k,v in config.get('ppa_requirements',{}).items() if 'max' in v)
            if case==stereo: assert m['dsp']==4480
            if role=='Diagnostic control':
                refs[case]=max(refs[case],m['wns_ns']) if status=='PASS' else refs[case]
            else:
                row.update(target=refs[case],delta_ns=round(m['wns_ns']-refs[case],3),
                           improved=status=='PASS' and m['wns_ns']>refs[case])
            row.update({k:m[k] for k in ('wns_ns','whs_ns','lut','ff','bram_tiles','dsp')})
            row['worst']=paths((p/'critical_paths.rpt').read_text())[0]
    elif (p/'vivado.log').is_file():
        cmd=[l.split()[1] for l in (p/'vivado.log').read_text(errors='replace').splitlines() if l.startswith('Command: ') and len(l.split())>1]
        row.update(status=cmd[-1] if cmd else 'Vivado')
    else: row.update(status='Preparing')
    print(row,flush=True)
    summary.append(row)
if control.is_dir(): inspect(control,'Diagnostic control')
for w in sorted((base/'runs').glob('*/repair-*')): inspect(w,'Lego')
with (base/'review.jsonl').open('a') as log:
    log.write(json.dumps(summary)+'\n')
def number(n): return '—' if n is None else f'{n:+.3f}'
md=['# Implementation review','',f'Checked {now}. All slack values are ns. Only legal routes receive scores. [Analysis](README.md)','','| Design | Trial | Status | Setup | Hold | Target to beat | Difference | Improved |','|---|---|---|---:|---:|---:|---:|---|']
for row in summary:
    w=base/row['dir']
    link='physical/critical_paths.rpt' if 'worst' in row else ('physical/vivado.log' if (w/'physical/vivado.log').is_file() else '.')
    md.append('| '+' | '.join([row['case'],f"[{row['version']}]({row['dir']}/{link})",row['status'],
        *[number(row.get(k)) for k in ('wns_ns','whs_ns','target','delta_ns')],
        ('Yes' if row['improved'] else 'No') if 'improved' in row else '—'])+' |')
(base/'STATUS.md').write_text('\n'.join(md)+'\n')
