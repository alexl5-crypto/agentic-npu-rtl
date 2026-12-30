from pathlib import Path
import re,json,collections
for f in Path('.').glob('*.conflicts.txt'):
 groups=collections.Counter()
 examples={}
 for line in f.open():
  if not line.strip():continue
  net=line.strip()
  if net.endswith(':'):continue
  if '/acc_out_reg/P[' in net:g='Accumulator DSP output'
  elif '/lookup/' in net:g='Read selector'
  elif '/row[' in net and '.col[' in net:g='Other PE wire'
  elif 'g_lane' in net or 'skew' in net:g='Skew'
  elif 'memory' in net or '_data' in net:g='Memory or load'
  elif 'clear_wave' in net or 'busy' in net:g='Compute control'
  else:g='Other'
  groups[g]+=1
  examples.setdefault(g,net)
 info=dict(counts=groups,total=sum(groups.values()),example=examples)
 info['reported_conflicts']=int(re.search(r'nets with resource conflicts.+?:\s*(\d+)',(f.with_name(f.name.replace('.conflicts.txt','.route.rpt'))).read_text())[1])
 info['missing_names']=info['reported_conflicts']-info['total']
 assert info['total']==len(set(f.read_text().splitlines()))
 assert 0<=info['missing_names'] and info['total']>0.999*info['reported_conflicts']
 info['accumulator_percent']=round(groups['Accumulator DSP output']*100/info['total'],1)
 print(f,info['total'],info['reported_conflicts'],info['missing_names'],info['accumulator_percent'],groups)
 f.with_suffix('.json').write_text(json.dumps(info,indent=2)+'\n')
