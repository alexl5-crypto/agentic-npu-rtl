from pathlib import Path
import pytest
from multigent.comp_pipe.timing_rules import classify
from multigent.comp_pipe.integration import read_catalog
from multigent.orchestration.ppa_node import make_ppa_node

def sample(src, dst, fanout=1000, route=2.3):
    return (f'Slack (MET) : 0.100ns\n Source: {src}\n Destination: {dst}\n'
            f' Path Type: Setup (Max at Slow Process Corner)\n'
            f' Data Path Delay: 2.400ns (logic 0.100ns (4.2%)  route {route}ns (95.8%))\n'
            f' net (fo=182699, unset)\n net (fo={fanout}, routed)\n')

def test_credit_sink_rule_rejects_wrong_pin_and_clock_fanout():
    args=('core/replies/wr_ptr_reg[2]/C','core/replies/tail_reg_0/RAMA/WADR2')
    assert classify(sample(*args),.22,.24)=='stripe-reply'
    assert classify(sample(*args),.25,.24) is None
    assert classify(sample(*args,fanout=6),.22,.24) is None
    assert classify(sample(*args,route=.5),.22,.24) is None
    assert classify(sample(*args).replace('WADR2','D'),.22,.24) is None
    assert classify('',-1,0) is None

def test_clear_rule_needs_repeated_reset_and_a_matching_source():
    a=sample('u/busy_reg_replica/C','pe/acc_out_reg/DSP_OUTPUT_INST/RSTP')
    b=sample('u/clear_wave_reg[11]/C','pe/acc_out_reg/DSP_OUTPUT_INST/RSTP')
    assert classify(a+b,-.1,.02)=='wave-clear'
    assert classify(a,-.1,.02) is None
    assert classify((a+b).replace('RSTP','CEP'),-.1,.02) is None
    assert classify((a+b).replace('busy_reg','other'),-.1,.02) is None

def test_repair_catalog():
    catalog,_=read_catalog(Path(__file__).parents[1]/'comp_pipe/catalog.json')
    entries={item['module']:item for item in catalog['components']}
    assert entries['cp_striped_credit_sink']['requires']==['cp_credit_sink']
    assert {x['child'] for x in entries['cp_wave_stereo_engine']['dependency_bindings']} == {
        'cp_systolic_skew','cp_wave_mac','cp_p3_stereo_spatial_readout'}

@pytest.mark.parametrize('key,old,new,keep',[
    ('wns_ns',.2,.3,False),('wns_ns',.3,.2,True),('whs_ns',.2,.2,True),('lut',50,60,True),('lut',60,50,False)])
def test_ppa_direction(key,old,new,keep):
    def result(value):return {'status':'PASS','metrics':{key:value}}
    best={'architecture_version':1,'synthesis_result':result(old)}
    state=dict(architecture_version=1,verification_status='PASS',synthesis_result=result(new),
        verification_evidence={'status':'PASS'},best_candidate=best,ppa_objective=key)
    update=make_ppa_node(object())(state)
    assert update['best_candidate']['synthesis_result']==result(old if keep else new)

def test_tile_address_requires_a_dominant_direct_selector_and_a_missed_target():
    src='pair/grid[0].engine/lookup/direct.row_q_reg[0]/C'
    dst='pair/grid[0].engine/lookup/spatial/g_level[0].g_row[16].g_col[14].g_leaf.g_pick.words_reg[16][14][46]/D'
    a=sample(src,dst,fanout=27648)
    b=sample(src.replace('row_q','col_q'),dst,fanout=27648)
    unrelated=sample('x/acc/C','y/reg/D')
    assert classify(a+b+unrelated,-1.316,-.195)=='tile-address'
    assert classify(a+b,.061,-.572) is None
    assert classify(a+unrelated,-1,0) is None
    assert classify((a+b).replace('direct.','linear.'),-1,0) is None
    assert classify((a+b).replace('27648','384'),-1,0) is None
    assert classify((a+b).replace('g_level[0]','g_level[1]'),-1,0) is None
    assert classify(sample(src,dst,fanout=27648,route=.3)*2,-1,0) is None
    c,_=read_catalog(Path(__file__).parents[1]/'comp_pipe/catalog.json')
    modules={x['module']:x for x in c['components']}
    assert modules['cp_p4_tiled_readout']['ports']==modules['cp_p3_stereo_spatial_readout']['ports']
    assert modules['cp_p4_tiled_readout']['requires']==['cp_indexed_readout']
