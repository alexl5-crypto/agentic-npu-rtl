"""Post-route component choices. Refuse an unrelated or already improved design."""
from __future__ import annotations
import re

RULES = {
    'tile-address': ('cp_p3_stereo_spatial_readout','cp_p4_tiled_readout',
        'For registered direct row and column requests, localize the two low bits of '
        'each coordinate at the 4x4 tile addressed on T. Preserve T+1 sampling of old '
        'accumulators even on a simultaneous clearing launch. Register each local '
        'selection level and delay the tile index to the T+3 merge. Keep one reserved '
        'reply, the original seven-edge internal response and external latency.'),
    'stripe-reply': ('cp_credit_sink', 'cp_striped_credit_sink',
        'Split a wide, ordered queue into 128-bit or narrower local FIFOs. Keep the '
        'same depth and identical reset, reserve, commit and retire events on each stripe. '
        'Use one representative ready/valid pair only if occupancy is independent of data.'),
    'wave-clear': ('cp_p3_stereo_engine','cp_wave_stereo_engine',
        'Use only for a zero-padded, non-stalling systolic grid with a complete drain. '
        'Remove busy and global reset from PE feedback. Force fresh after abort. '
        'Send each diagonal a registered clear exactly one edge before k=0 and preserve '
        'the previous result snapshot on simultaneous read and restart.'),
}

def paths(report: str):
    """Extract routed data nets, excluding unset clock nets, from expanded Vivado paths."""
    out=[]
    for part in re.split(r'(?m)^Slack \(',report)[1:]:
        src=re.search(r'Source:\s+(\S+)',part)
        dst=re.search(r'Destination:\s+(\S+)',part)
        delays=re.search(r'Data Path Delay:\s+([.\d]+)ns.*?route\s+([.\d]+)ns',part)
        if not src or not dst or not delays or 'Setup (Max' not in part:
            continue
        total,route=map(float,delays.groups())
        fo=max(map(int,re.findall(r'net \(fo=(\d+), routed\)',part)),default=0)
        out.append(dict(source=src[1],destination=dst[1],fanout=fo,total_ns=total,route_ns=route))
    return out

def classify(report: str, setup: float, target: float):
    sample=paths(report)
    if not sample or setup>target:
        return None
    p=sample[0]
    if p['route_ns'] < .8 * p['total_ns']:
        return None
    def leaf_select(x):
        return (re.search(r'/lookup/direct\.(?:row|col)_q_reg\[0\]',x['source'])
                is not None and '/spatial/g_level[0].' in x['destination']
                and '.g_leaf.g_pick.words_reg' in x['destination']
                and x['fanout'] >= 4096 and x['route_ns'] >= .8*x['total_ns'])
    if leaf_select(p) and sum(map(leaf_select,sample)) >= max(2,len(sample)//2+1):
        return 'tile-address'
    if ('wr_ptr_reg' in p['source'] and '/WADR' in p['destination']
        and 'tail_reg' in p['destination'] and p['fanout']>=512):
        return 'stripe-reply'
    def dsp_clear(x):
        return (any(k in x['source'] for k in ('busy_reg','clear_wave_reg'))
                and '/acc_out_reg/' in x['destination'] and x['destination'].endswith('/RSTP'))
    if dsp_clear(p) and sum(map(dsp_clear,sample)) >= max(2,len(sample)//2+1):
        return 'wave-clear'
    return None
