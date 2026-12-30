"""Check the mapped routing risks identified for the fixed FFN and hybrid builds."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re


FFN = 'b0001-03-gated-ffn'
HYBRID = 'b0002-10-hybrid'
TOPS = {FFN: 'b0001_03_gated_ffn_top', HYBRID: 'b0002_10_hybrid_top'}
EXPECTED_DSPS = 4096
# These are experiment gates for the archived U280 builds. The routed FFN used
# 384 MUXF8s. Its failed tiled candidate used 12,288 and had 49,152 sinks on each
# of two column bits. A successful hybrid uses 258 GEMV BRAM tiles and zero LUTRAM.
FFN_MAX_MUXF8 = 4096
COMMAND_FANOUT_LIMIT = 10000
HYBRID_MIN_GEMV_BRAM_TILES = 258


def report_rows(text):
    for line in text.splitlines():
        if line.startswith('|') and line.endswith('|'):
            yield [field.strip() for field in line[1:-1].split('|')]


def report_number(rows, name):
    for row in rows:
        if len(row) >= 2 and row[0] == name:
            try:
                return float(row[1].replace(',', ''))
            except ValueError:
                break
    return None


def gemv_memory(rows):
    """Use the inclusive GEMV row. Its child rows would double count resources."""
    header = None
    for row in rows:
        if 'Instance' in row and 'Module' in row:
            header = {name: i for i, name in enumerate(row)}
            continue
        if (header is not None and len(row) == len(header)
                and row[header['Module']] == 'gemv_engine'
                and row[header['Instance']] == 'u_gemv_engine'):
            try:
                lutram = int(row[header['LUTRAMs']].replace(',', ''))
                ramb36 = int(row[header['RAMB36']].replace(',', ''))
                ramb18 = int(row[header['RAMB18']].replace(',', ''))
            except (KeyError, ValueError):
                return None
            return {'lutram_luts': lutram, 'ramb36': ramb36, 'ramb18': ramb18,
                    'bram_tiles': ramb36 + ramb18 / 2}
    return None


def command_fanout(text, case):
    pattern = (r'cmd_(?:row|col)|read_(?:row|col)_q[01]' if case == FFN
               else r'load_cmd_payload|read_req_reg')
    nets = [
        {'net': row[0], 'sink_pins': int(row[1].replace(',', '')), 'driver': row[2]}
        for row in report_rows(text)
        if len(row) >= 3 and row[1].replace(',', '').isdigit()
    ]
    if not nets:
        return None
    matches = [row for row in nets if re.search(pattern, row['net'])]
    return {
        'nets_reported': len(nets),
        'largest_observed_sinks': max((row['sink_pins'] for row in matches), default=None),
        # This is a top-N report. A net left out can have at most as many sinks
        # as the last entry. Treat an unsorted table as unknown.
        'omitted_net_upper_bound': (nets[-1]['sink_pins']
                                    if all(a['sink_pins'] >= b['sink_pins']
                                           for a, b in zip(nets, nets[1:])) else None),
        'highest_matching_nets': sorted(matches, key=lambda row: -row['sink_pins'])[:8],
        'name_pattern': pattern,
    }


def inspect(case, *, utilization, fanout, hierarchy, log):
    limits = {'dsp_count': EXPECTED_DSPS, 'command_sink_pins_max': COMMAND_FANOUT_LIMIT}
    if case == FFN:
        limits['muxf8_max'] = FFN_MAX_MUXF8
    else:
        limits.update(gemv_lutram_luts_max=0, gemv_bram_tiles_min=HYBRID_MIN_GEMV_BRAM_TILES)
    evidence = {}
    reasons = []
    unknown = []
    reports = {}
    for name, path in {'utilization': utilization, 'fanout': fanout,
                       'hierarchy': hierarchy, 'log': log}.items():
        if not path.is_file():
            unknown.append(f'Missing {name} report: {path}')
            continue
        raw = path.read_bytes()
        reports[name] = raw.decode(errors='replace')
        evidence[name] = {'path': str(path), 'sha256': hashlib.sha256(raw).hexdigest()}
        if name != 'log':
            design = re.search(r'^\| Design\s*:\s*(\S+)\s*$', reports[name], re.M)
            device = re.search(r'^\| Device\s*:\s*(\S+)\s*$', reports[name], re.M)
            if (not design or design.group(1) != TOPS[case] or not device
                    or device.group(1) not in {'xcu280', 'xcu280-fsvh2892', 'xcu280-fsvh2892-2L-e'}):
                unknown.append(f'{name} report does not identify the expected {TOPS[case]} U280 build')
                del reports[name]

    observed = {}
    total = list(report_rows(reports.get('utilization', '')))
    dsp_count = report_number(total, 'DSPs')
    observed['dsp_count'] = dsp_count
    if dsp_count is None:
        unknown.append('Could not read the mapped DSP count')
    elif dsp_count != EXPECTED_DSPS:
        reasons.append(f'Mapped DSP count is {dsp_count:g}, expected {EXPECTED_DSPS}')

    commands = command_fanout(reports.get('fanout', ''), case)
    observed['command_fanout'] = commands
    if commands is None:
        unknown.append('Could not read the command fanout report')
    elif (commands['largest_observed_sinks'] or 0) > COMMAND_FANOUT_LIMIT:
        name = commands['highest_matching_nets'][0]['net']
        reasons.append(f'{name} drives {commands["largest_observed_sinks"]:,} sinks, limit {COMMAND_FANOUT_LIMIT:,}')
    elif commands['omitted_net_upper_bound'] is None or commands['omitted_net_upper_bound'] > COMMAND_FANOUT_LIMIT:
        unknown.append('The fanout table does not bound omitted command nets below the configured limit')

    if case == FFN:
        muxf8 = report_number(total, 'MUXF8')
        # A full primitive table may omit unused primitive types.
        if muxf8 is None and re.search(r'^\|\s*Ref Name\s*\|\s*Used\s*\|', reports.get('utilization', ''), re.M):
            muxf8 = 0
        observed['muxf8'] = muxf8
        if muxf8 is None:
            unknown.append('Could not read MUXF8 from the mapped primitive table')
        elif muxf8 > FFN_MAX_MUXF8:
            reasons.append(f'Mapped {muxf8:,.0f} MUXF8s, limit {FFN_MAX_MUXF8:,}')
    else:
        memory = gemv_memory(report_rows(reports.get('hierarchy', '')))
        observed['gemv_memory'] = memory
        observed['block_ram_tiles'] = report_number(total, 'Block RAM Tile')
        fallback = [
            line.strip() for line in reports.get('log', '').splitlines()
            if '8-6849' in line and 'LUTRAM' in line and 'block' in line
        ]
        observed['block_to_lutram_warning_count'] = len(fallback)
        observed['example_block_to_lutram_warnings'] = fallback[:2]
        if memory is None:
            unknown.append('Could not read the inclusive GEMV memory utilization row')
        else:
            if memory['lutram_luts'] > 0:
                reasons.append(f'GEMV mapped {memory["lutram_luts"]:,} LUTRAM LUTs, expected zero')
            if memory['bram_tiles'] < HYBRID_MIN_GEMV_BRAM_TILES:
                reasons.append(f'GEMV mapped {memory["bram_tiles"]:g} BRAM tiles, '
                               f'expected at least {HYBRID_MIN_GEMV_BRAM_TILES}')

    return {'case': case, 'status': 'REJECT' if reasons else 'UNKNOWN' if unknown else 'PASS',
            'observed': observed, 'limits': limits, 'failed_checks': reasons,
            'missing_evidence': unknown, 'evidence': evidence,
            'scope': 'Mapped pre-route checks for this pinned U280 experiment. A pass does not establish legal routing.'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--case', required=True, choices=(FFN, HYBRID))
    parser.add_argument('--bundle', required=True, type=Path)
    parser.add_argument('--output', type=Path)
    filenames = {'utilization': 'pre_route_utilization.rpt', 'fanout': 'pre_route_high_fanout.rpt',
                 'hierarchy': 'pre_route_hierarchy.rpt', 'log': 'vivado.log'}
    for option in filenames:
        parser.add_argument(f'--{option}', type=Path, help='Override the bundle report path')
    args = parser.parse_args()
    files = {name: getattr(args, name) or args.bundle / filename for name, filename in filenames.items()}
    result = inspect(args.case, **files)
    if args.output:
        args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps({key: result[key] for key in ('case', 'status', 'failed_checks', 'missing_evidence')}))
    return {'PASS': 0, 'REJECT': 1, 'UNKNOWN': 2}[result['status']]


if __name__ == '__main__':
    raise SystemExit(main())
