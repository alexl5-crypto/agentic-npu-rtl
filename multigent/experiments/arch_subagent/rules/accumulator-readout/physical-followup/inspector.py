"""Zero-model physical follow-up to the source-only accumulator inspector.

Optional reports are evidence, not proof of causality. Missing evidence is
UNKNOWN, never NO_TRIGGER. Retrospective thresholds require held-out evaluation.
The historical inspectors and default LangGraph remain unchanged.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import re


def read(path):
    return path.read_text(errors='replace') if path and path.is_file() else None


def inspect(*, log=None, hierarchy=None, fanout=None, geometry=None):
    issues, unknown, hashes = [], [], {}
    inputs = {'synthesis_log': log, 'hierarchy': hierarchy, 'fanout': fanout, 'geometry': geometry}
    raw = {}
    for key, path in inputs.items():
        raw[key] = read(path)
        if raw[key] is None:
            unknown.append(key)
        else:
            hashes[key] = {'path': str(path), 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()}
    if raw['synthesis_log'] is not None and raw['hierarchy'] is not None:
        warnings = [line.strip() for line in raw['synthesis_log'].splitlines()
                    if '8-6849' in line and 'LUTRAM' in line and 'block' in line]
        banks = []
        # Vivado report_utilization -hierarchical column names/order.
        for line in raw['hierarchy'].splitlines():
            fields = [x.strip() for x in line.split('|')]
            if len(fields) >= 13 and fields[5].isdigit() and int(fields[5]) > 0:
                banks.append({'instance': fields[1], 'lutram_luts': int(fields[5]),
                              'ramb36': fields[8], 'ramb18': fields[9]})
        if warnings and banks:
            issues.append({'rule': 'REQUESTED_BRAM_FELL_BACK_TO_LUTRAM',
                           'warning_examples': warnings[:4], 'hierarchy_evidence': banks,
                           'hint': 'Locate the named memories and qualify supported ports, clock, enable, depth and collision semantics. Extract a synchronous RAM bank with preserved hierarchy if supported. Confirm actual BRAM primitives before claiming a fix; a ram_style attribute alone is insufficient.'})
    if raw['fanout'] is not None:
        nets = []
        for line in raw['fanout'].splitlines():
            f = [x.strip() for x in line.split('|')]
            if len(f) == 5 and f[2].isdigit() and int(f[2]) >= 10000:
                if f[1].lower() not in ('rst', 'reset', 'clk', 'clock'):
                    nets.append({'net': f[1], 'sink_pins': int(f[2]), 'driver_type': f[3]})
        if nets:
            issues.append({'rule': 'BROAD_NONCLOCK_COMMAND_DISTRIBUTION', 'nets': nets,
                           'hint': 'Trace each net to its RTL source and consumers. Reduce memory implementation fanout first where applicable. Preserve truly local register copies if control remains broad; preserve data/address/valid alignment and the accumulator snapshot edge. Do not add metadata latency without proving producer lifetime.'})
    if raw['geometry'] is not None:
        data = json.loads(raw['geometry'])
        spread = []
        for engine, stats in data['engines'].items():
            if stats['tile_count'] and stats['half_height_or_more_tiles'] / stats['tile_count'] >= 0.25:
                spread.append({'engine': engine, **{k: v for k, v in stats.items() if k != 'tiles'}})
        if spread:
            issues.append({'rule': 'LOGICAL_READOUT_TILES_NOT_PHYSICALLY_LOCAL', 'engines': spread,
                           'hint': 'A bounded selector tree survived but its source tiles are scattered. Preserve the systolic forwarding topology and use column-oriented registered collection or explicit compatible hierarchy/locality guidance. Avoid full-result snapshots, global final muxes and speculative whole-array remapping. Check placed producer/register locality on the new exact netlist.'})
    return {'version': 'physical-followup-v1', 'model_calls': 0, 'issues': issues,
            'status': 'TRIGGERED' if issues else ('UNKNOWN' if unknown else 'NO_TRIGGER'),
            'missing_evidence': unknown, 'inputs': hashes,
            'scope': 'Experimental report-assisted follow-up; no automatic graph hook or routing guarantee'}


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    for name in ('log', 'hierarchy', 'fanout', 'geometry'):
        p.add_argument('--' + name, type=Path)
    p.add_argument('--output', type=Path)
    args = p.parse_args()
    result = inspect(**{k: getattr(args, k) for k in ('log', 'hierarchy', 'fanout', 'geometry')})
    text = json.dumps(result, indent=2) + '\n'
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(text)
    else:
        print(text, end='')
