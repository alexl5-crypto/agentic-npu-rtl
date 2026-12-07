"""Zero-API, single-rule inspector for unregistered global accumulator readout.

This is a conservative source graph, not a complete SystemVerilog compiler.
Registers cut propagation. Distributed local capture is reported separately;
neither a clear result nor generated RTL is a correctness approval.
"""
import ast
import hashlib
from pathlib import Path
import re


RULE = ('A large PE accumulator collection reaches a response/data register through an unregistered selector. '
        'Pipeline the accumulator readout: select locally within rows/groups/tiles, register those local results, '
        'then select among the registered groups in a later existing response stage. A register only after the '
        'entire global mux, or purely combinational hierarchical groups, does not fix this. Keep indexes/valid/payload '
        'aligned and preserve the frozen response latency, ordering and backpressure. Reuse existing payload-delay '
        'stages; do not add an extra request-capture cycle in front. Preserve PE arithmetic, engine/lane count, '
        'operand storage, compute schedule, ports and clock. If the contract cannot accommodate staging, report '
        'ARCHITECTURE_CONFLICT rather than claiming a latency-preserving patch. Change only the listed readout cones.')


def clean(text):
    return re.sub(r'/\*.*?\*/|//[^\n]*', lambda m: '\n'*m[0].count('\n'), text, flags=re.S)


def mask_for_headers(text):
    chars=list(text)
    for match in re.finditer(r'\bfor\s*\(',text):
        depth=0
        for i in range(text.index('(',match.start()),len(text)):
            if text[i]=='(':depth+=1
            elif text[i]==')':
                depth-=1
                if depth==0:
                    for j in range(match.start(),i+1):
                        if chars[j]!='\n':chars[j]=' '
                    break
    return ''.join(chars)


def number(expr, values):
    try:
        tree=ast.parse(expr.strip(),mode='eval')
        def visit(node):
            if isinstance(node,ast.Expression):return visit(node.body)
            if isinstance(node,ast.Constant) and type(node.value) is int:return node.value
            if isinstance(node,ast.Name):return values[node.id]
            if isinstance(node,ast.BinOp):
                a,b=visit(node.left),visit(node.right)
                if isinstance(node.op,ast.Add):return a+b
                if isinstance(node.op,ast.Sub):return a-b
                if isinstance(node.op,ast.Mult):return a*b
                if isinstance(node.op,(ast.Div,ast.FloorDiv)):return a//b
            raise ValueError('Unsupported expression')
        return visit(tree)
    except (ValueError,KeyError,SyntaxError,ZeroDivisionError):
        return None


def capacity(text, name, values):
    pattern=r'\b(?:logic|wire|reg)\s+(?:signed\s+)?(?P<packed>(?:\[[^;\n]+?\]\s*)*)'+re.escape(name)+r'\b(?P<unpacked>(?:\s*\[[^;\n]+?\])*)'
    match=re.search(pattern,text)
    if not match:return 1
    raw_dims=re.findall(r'\[([^]]+)\]',match['unpacked'])
    count=1
    for dim in raw_dims:
        if ':' in dim:
            a,b=dim.split(':',1);hi,lo=number(a,values),number(b,values)
            if hi is None or lo is None:return None
            count*=abs(hi-lo)+1
        else:
            size=number(dim,values)
            if size is None:return None
            count*=size
    if raw_dims:return count
    packed=re.findall(r'\[([^]:]+):([^]]+)\]',match['packed'])
    if packed:
        bits=1
        for a,b in packed:
            hi,lo=number(a,values),number(b,values)
            if hi is None or lo is None:return None
            bits*=abs(hi-lo)+1
        if bits>=96:return bits//values.get('ACC_W',values.get('ACC_WIDTH',48))
    return 1


def inspect_rtl(rtl_dir, minimum_words=65):
    sources={p.relative_to(rtl_dir).as_posix():p.read_text() for p in sorted(Path(rtl_dir).rglob('*.sv'))}
    modules={}
    for path,raw in sources.items():
        text=clean(raw)
        for match in re.finditer(r'\bmodule\s+([A-Za-z_]\w*)\b(.*?)\bendmodule\b',text,re.S):
            body=match[0];values={}
            for _ in range(3):
                for p in re.finditer(r'\b(?:parameter|localparam)\s+(?:(?:int|integer|unsigned|signed)\s+)*([A-Za-z_]\w*)\s*=\s*([^,;\n)]+)',body):
                    n=number(p[2],values)
                    if n is not None:values[p[1]]=n
            loops=set(re.findall(r'\bfor\s*\(\s*(?:(?:int|integer|genvar)\s+)?([A-Za-z_]\w*)\s*=',body))
            assignments=mask_for_headers(body)
            # Keep a condition such as if (sum_valid[r]) out of the following
            # accumulator assignment's LHS. The old permissive index pattern
            # swallowed "] ) accum[r]" and misidentified the feedback register.
            # Support one nested subscript level without crossing its brackets.
            subscript=r'\[[^\[\];\n]*(?:\[[^\[\];\n]*\][^\[\];\n]*)*\]'
            lhs=r'\b([A-Za-z_]\w*)(\s*(?:'+subscript+r'\s*)*)'
            seq=list(re.finditer(lhs+r'<=\s*([^;]+);',assignments))
            comb=list(re.finditer(lhs+r'(?<![<>=!])=(?!=)\s*([^;]+);',assignments))
            modules[match[1]]={'path':path,'body':body,'line_offset':text[:match.start()].count('\n'),
                'values':values,'loops':loops,'seq':seq,'comb':comb}
    origins={};root_words={};edges=[];bindings=[]
    for name,m in modules.items():
        text=m['body']
        dependencies={}
        for a in m['comb']:
            if a.start()>=text.find(';') and a[1] not in m['values']:
                dependencies.setdefault(a[1],set()).update(re.findall(r'\b[A-Za-z_]\w*\b',a[3]))
        for assignment in m['seq']:
            signal,index,rhs=assignment[1],assignment[2],assignment[3]
            if not re.search(r'acc|sum|partial',signal,re.I):continue
            if re.search(r'cnt|count|index|idx',signal,re.I):continue
            feedback=set(re.findall(r'\b[A-Za-z_]\w*\b',rhs))
            for _ in range(len(dependencies)+1):
                expanded=feedback|set().union(*(dependencies.get(v,set()) for v in feedback))
                if expanded==feedback:break
                feedback=expanded
            if '+' in rhs and signal in feedback:
                if '[' in index and not (set(re.findall(r'\b\w+\b',index))&m['loops']):
                    continue  # An addressed RAM update is not a parallel PE register bank.
                node=(name,signal);origins.setdefault(node,set()).add(node)
                root_words[node]=capacity(text,signal,m['values'])
        for assignment in m['comb']:
            if assignment.start()<text.find(';') or assignment[1] in m['values']:
                continue
            dst=(name,assignment[1])
            for rhs in re.findall(r'\b[A-Za-z_]\w*\b',assignment[3]):edges.append(((name,rhs),dst))
        for child in modules:
            for instance in re.finditer(r'\b'+re.escape(child)+r'\s*(?:#\s*\(.*?\)\s*)?\w+\s*\((.*?)\)\s*;',text,re.S):
                for port,actual in re.findall(r'\.\s*(\w+)\s*\(\s*(\w+)',instance[1]):
                    bindings.append(((child,port),(name,actual)))
    for _ in range(max(12,len(modules)*4)):
        changed=False
        for src,dst in edges:
            if src in origins:
                old=len(origins.setdefault(dst,set()));origins[dst]|=origins[src];changed|=len(origins[dst])!=old
        for a,b in bindings:
            for src,dst in [(a,b),(b,a)]:
                if src not in origins:continue
                old=len(origins.setdefault(dst,set()));origins[dst]|=origins[src]
                cap=capacity(modules[dst[0]]['body'],dst[1],modules[dst[0]]['values'])
                if cap is None or cap>=minimum_words:
                    origins[dst].add(dst);root_words[dst]=cap
                changed|=len(origins[dst])!=old
        if not changed:break
    issues=[];partitions=[]
    for name,m in modules.items():
        for assignment in m['seq']:
            lhs,index,rhs=assignment[1],assignment[2],assignment[3]
            if (name,lhs) in root_words:continue
            if not re.search(r'data|payload|resp|rsp|read|rd[_0-9]|sel.*reg|group.*reg|local.*reg',lhs,re.I):continue
            reached=set()
            for signal in re.findall(r'\b[A-Za-z_]\w*\b',rhs):reached|=origins.get((name,signal),set())
            large=sorted(o for o in reached if root_words.get(o) is None or root_words.get(o,1)>=minimum_words)
            if not large:continue
            line=m['line_offset']+m['body'][:assignment.start()].count('\n')+1
            record={'module':name,'file':m['path'],'line':line,'destination':lhs+index.strip(),
                'assignment':assignment[0].strip(),'accumulator_sources':[{'module':o[0],'signal':o[1],'words':root_words[o]} for o in large]}
            loop_capture=bool(set(re.findall(r'\b\w+\b',index))&m['loops'])
            indexed_rhs=re.findall(r'\b(\w+)\s*\[',rhs)
            if loop_capture and indexed_rhs:
                partitions.append(record)
            else:
                issues.append(record)
    affected=set()
    for issue in issues:
        affected.add(issue['module'])
        affected.update(o['module'] for o in issue['accumulator_sources'] if o['words'] is None or o['words']>=minimum_words)
    return {'rule':'UNREGISTERED_GLOBAL_ACCUMULATOR_READOUT','status':'TRIGGERED' if issues else 'NO_TRIGGER',
        'model_calls':0,'minimum_words':minimum_words,'issues':issues,'registered_partition_candidates':partitions,
        'affected_modules':sorted(affected),'protected_modules':sorted(set(modules)-affected),'hint':RULE,
        'accumulator_roots_examined':[{'module':o[0],'signal':o[1],'words':n} for o,n in sorted(root_words.items())],
        'rtl_sha256':{p:hashlib.sha256(t.encode()).hexdigest() for p,t in sources.items()},
        'limitations':'Source heuristic with register cuts; no-trigger/partition detection is not approval. Codex must independently inspect RTL, latency and locality before implementation.'}
