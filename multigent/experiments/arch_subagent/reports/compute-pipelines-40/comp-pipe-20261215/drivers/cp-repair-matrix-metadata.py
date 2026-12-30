from pathlib import Path
from jsonschema import Draft202012Validator
import json
from multigent.agents.architect import ArchitectAgent, ARCHITECT_OUTPUT_SCHEMA
from multigent.comp_pipe.integration import read_catalog
from multigent.comp_pipe.study import save

root=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs')
for case in ['b0001-01-qkv','b0001-02-attention','b0001-06-gru']:
 w=root/case/'r02'
 trace=json.loads((w/'logs/agent_traces/architect-r02.json').read_text())
 c=json.loads(trace['attempts'][-1]['output_text'])
 ar=c['architecture_contract'];ints=c['interface_contract']
 ops={o['name']:o for o in ar['operations']}
 if case=='b0001-01-qkv':
  ops['scalar_result_readout']['inputs']+=['output_q_tile','output_k_tile','output_v_tile']
  for n in ['k_projection_matmul','v_projection_matmul']:
   ops[n]['outputs']=[v for v in ops[n]['outputs'] if v not in ('eng_busy_vec','eng_done_vec')]
  flags=['eng_busy_vec','eng_done_vec']
  signals=['eng_busy','eng_done']
 elif case=='b0001-02-attention':
  ops['result_readout']['inputs'].append('sticky_error_flags')
  ops['result_readout']['outputs'].remove('sticky_error_flags')
  flags=['engine_busy_flags','engine_done_flags','sticky_error_flags']
  signals=['engine_busy','engine_done','sticky_error']
 else:
  ops['operand_load']['outputs']+=['weight_matrix','hidden_vector']
  ops['recurrent_projection_gemv']['inputs'].append('operand_memories_state')
  flags=['busy_level','done_pulse']
  signals=['busy','done']
 ints['channels'].append({'name':'engine_status','direction':'output','protocol_profile':'custom',
                          'purpose':'Per-engine status pins sampled independently of result transfers.',
                          'data_objects':flags,'metadata':[],
                          'framing':'Status flags remain separate from command and result transactions.',
                          'ordering':'Each bit always identifies the same engine.',
                          'backpressure':'Status pins have no ready handshake.'})
 save(w/'metadata-repair.json',c)
 try:
  Draft202012Validator(json.loads(ARCHITECT_OUTPUT_SCHEMA.read_text())).validate(c)
  catalog,sources=read_catalog(w/'catalog.json')
  ArchitectAgent()._persist_ready_candidate(c,w/'architecture',catalog,sources)
 except Exception as exc:
  print(case,type(exc).__name__,str(exc)[:350]);continue
 selection=json.loads((w/'architecture'/'comp_pipe_selection.json').read_text())
 save(w/'selection-result.json',{'status':'READY','selected':[a['module'] for a in selection['components']],
                                'repair':'Recovered exact saved response; operation links and status channels'})
 print(case,'READY',flush=True)
