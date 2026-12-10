"""Retrospective report screening for long serial DSP reductions.

A trigger requests RTL confirmation: DSP count alone cannot prove an algebraic
reduction or authorize reassociation. No model calls and no RTL mutations.
"""
from __future__ import annotations


def inspect_paths(paths):
    paths = sorted(paths, key=lambda p: int(p['rank']))
    routed = [p for p in paths if p['stage'] == 'routed']
    if not routed:
        return {'status': 'UNKNOWN', 'reason': 'No legally routed setup-path sample', 'model_calls': 0}
    worst = routed[0]
    deep = [p for p in routed if int(p['dsp_alu']) >= 8]
    if float(worst['slack_ns']) >= 0:
        return {'status': 'NO_TRIGGER', 'reason': 'Baseline meets setup timing', 'model_calls': 0}
    if int(worst['dsp_alu']) < 8 or len(deep) < (len(routed) + 1)//2:
        return {'status': 'NO_TRIGGER', 'reason': 'Serial DSP depth is not dominant in this sample', 'model_calls': 0}
    return {'status': 'TRIGGERED_REPORT_CANDIDATE', 'model_calls': 0,
            'deep_paths': len(deep), 'sampled_paths': len(routed),
            'representative_path': worst,
            'required_rtl_confirmation': 'Independent lane products are summed through combinational feedback before the first result register; not a required recurrence or ordered/saturating operator.',
            'hint': 'Locate the independent-product reduction. Replace the serial sum with a balanced tree, distributing work over existing pipeline stages where available. Preserve signed extension, modulo/overflow behavior, valid/tag alignment, initiation interval, stalls, reset and external latency. Keep true across-cycle accumulator feedback separate. Verify actual mapped arithmetic depth and legal routed setup/hold.'}
