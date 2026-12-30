"""Summarize the per-endpoint violations in setup_misses.rpt and the first 10k setup endpoints from the original r03 checkpoint."""
from pathlib import Path
import csv, re, collections
p=Path(__file__).resolve().parent
def family(src,dst):
    pin=dst.split('/')[-1].split('[')[0]
    if 'busy' in src: a='busy'
    elif 'clear_wave' in src: a='diagonal clear'
    elif 'lookup/' in src: a='readout'
    elif '.memory' in src: a='BRAM'
    elif 'skew_' in src: a='skew'
    elif 'u_pe/' in src: a='PE'
    elif 'phase' in src: a='phase'
    elif 'reading' in src: a='reading'
    elif 'read_valid' in src: a='read valid'
    else: a=src.split('/')[-2].split('_reg')[0]
    if 'lookup/' in dst: b='readout '+pin
    elif 'u_pe/' in dst: b='PE '+pin
    elif 'skew_' in dst: b='skew '+pin
    elif 'memory' in dst: b='BRAM '+pin
    else: b=dst.split('/')[-2].split('_reg')[0]+' '+pin
    return a+' → '+b
def get(pattern,t):
    result=re.search(pattern,t); return result.group(1) if result else ''
def classify_rpt(txt):
    for t in txt.split('Slack (')[1:]:
        slack=float(t.splitlines()[0].split()[2][:-2])
        a=get('Source: +(.+)',t); b=get('Destination: +(.+)',t)
        delays=re.findall(r'net \(fo=(\d+), routed\) +(\d+.\d+)',t)
        yield dict(slack=slack,source=a,destination=b,family=family(a,b),slr=' '.join(re.findall(r'SLR Crossing\[(.*?)\]',t)) or 'local',fanout=delays[-1][0],final_ns=delays[-1][1],route=get(r'route (\d+\.\d+)',t),logic=get(r'logic (\d+\.\d+)',t),engine=get(r'GEN_ENGINE\[(\d+)\]',b))
def compare(data):
    for fam in sorted(set(r['family'] for r in data),key=lambda x:min(float(r['slack']) for r in data if r['family']==x)):
        sub=[r for r in data if r['family']==fam]
        print(fam, len(sub), min(float(r['slack']) for r in sub), max(float(r['slack']) for r in sub), 'negative', sum(float(r['slack'])<0 for r in sub))
if (p/'setup_misses.rpt').exists():
    data=list(classify_rpt((p/'setup_misses.rpt').read_text()))
    with (p/'violations.csv').open('w') as f:
        w=csv.DictWriter(f,fieldnames=list(data[0]));w.writeheader();w.writerows(data)
    print('violations',len(data),len({r['destination'] for r in data}),sum(r['slack'] for r in data))
    compare(data)
    for k in ['slr','engine','family']:
        print(k,collections.Counter(r[k] for r in data))
    print(collections.Counter((r['family'],r['slr'],r['engine']) for r in data))
    print('bins',[(first,last,sum(first<=r['slack']<last for r in data)) for first,last in [(-1,-.2),(-.2,-.1),(-.1,-.05),(-.05,0)]])
if (p/'paths.tsv').exists():
    data=list(csv.DictReader((p/'paths.tsv').open(),delimiter='\t'))
    if data:
        print('paths.tsv',len(data),data[0],data[-1])
        for r in data: r['family']=family(r['source'],r['destination'])
        compare(data)
