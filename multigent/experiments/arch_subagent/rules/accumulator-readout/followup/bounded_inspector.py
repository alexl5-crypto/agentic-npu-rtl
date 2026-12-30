"""Check source-level fan-in per first readout register for supported RTL shapes.

The bracket-aware inspector discovers suspect captures and raw accumulator roots.
For a register bank fed by an element-aligned combinational bank, enumerate the
constant loop space and count actual source words reaching each destination.
Unknown shapes require review. Neither result predicts Vivado routability.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
from importlib.util import module_from_spec, spec_from_file_location
from itertools import product
import json
from pathlib import Path
import re

_parser_spec = spec_from_file_location('accumulator_readout_followup', Path(__file__).with_name('inspector.py'))
source_inspector = module_from_spec(_parser_spec)
_parser_spec.loader.exec_module(source_inspector)


_NAME = r'[A-Za-z_]\w*'
_LOOP = re.compile(
    rf'\bfor\s*\(\s*(?:(?:int|integer|genvar)\s+)?(?P<var>{_NAME})\s*=\s*(?P<lo>[^;]+);'
    r'\s*(?P=var)\s*(?P<relation><=?)\s*(?P<hi>[^;]+);'
    r'\s*(?:(?P=var)\s*\+\+|\+\+\s*(?P=var)|(?P=var)\s*=\s*(?P=var)\s*\+\s*1)\s*\)\s*begin\b'
)
_REGISTER_CAPTURE = re.compile(
    rf'{_NAME}\s*\[\s*(?P<idx>{_NAME})\s*\]\s*<=\s*(?P<bank>{_NAME})\s*\[\s*(?P=idx)\s*\];'
)
_BLOCK_TOKEN = re.compile(r'\bbegin\b|\bend\b')
_EXPR_IDS = re.compile(r'\b[A-Za-z_]\w*\b')
_MAX_STATIC_POINTS = 65_536


class UnsupportedCapture(ValueError):
    """A source feature prevents the guard from bounding the capture."""


def _constants(body):
    constants = {}
    declarations = re.findall(
        rf'\b(?:parameter|localparam)\s+(?:(?:int|integer|unsigned|signed)\s+)*({_NAME})\s*=\s*([^,;\n]+)',
        body,
    )
    declarations_by_name = defaultdict(list)
    for name, expr in declarations:
        declarations_by_name[name].append(expr)
    for name, expr in declarations:
        if len(declarations_by_name[name]) != 1:
            continue
        expr = expr.rstrip()
        if expr.endswith(')') and expr.count(')') == expr.count('(') + 1:
            expr = expr[:-1]  # Last parameter and the closing module header on one line.
        value = source_inspector.number(expr, constants)
        if value is not None:
            constants[name] = value
    return constants


def _loop_scopes(body):
    """Find braced monotonic loops, keeping the offsets of their bodies."""
    for loop in _LOOP.finditer(body):
        depth = 1
        for token in _BLOCK_TOKEN.finditer(body, loop.end()):
            depth += 1 if token[0] == 'begin' else -1
            if depth == 0:
                yield loop, token.start()
                break


def _substitute_aliases(expressions, region, loop_names, constants):
    """Expand single scalar aliases in the selecting loop, such as column offsets."""
    assignments = defaultdict(list)
    for found in re.finditer(rf'\b({_NAME})\s*(?<![<>=!])=(?!=)\s*([^;]+);',
                             source_inspector.mask_for_headers(region)):
        assignments[found[1]].append(found)

    # Expand only aliases that execute in the same or an enclosing lexical
    # block, and whose write follows a statement or block boundary. An alias
    # written in a separate conditional branch may carry a stale index.
    def block_path(offset):
        path = []
        for token in _BLOCK_TOKEN.finditer(region[:offset]):
            if token[0] == 'begin':
                path.append(token.start())
            elif path:
                path.pop()
        return path

    sink_path = block_path(len(region))

    def expand(expr, chain=()):
        def resolve(match):
            name = match[0]
            if name in constants or name in loop_names:
                return name
            drivers = assignments.get(name, [])
            if len(drivers) != 1 or name in chain:
                raise UnsupportedCapture(f'Unresolved or multiply assigned index {name}')
            write = drivers[0]
            prefix = region[:write.start()].rstrip()
            path = block_path(write.start())
            if path != sink_path[:len(path)] or (prefix and not re.search(r'(?:;|\bbegin|\bend)$', prefix)):
                raise UnsupportedCapture(f'Cannot prove that index alias {name} is set before use')
            return '(' + expand(write[2], (*chain, name)) + ')'
        return _EXPR_IDS.sub(resolve, expr)

    return [expand(expr) for expr in expressions]


def _capture_bound(body, record):
    match = _REGISTER_CAPTURE.fullmatch(record['assignment'])
    if not match:
        raise UnsupportedCapture('Capture is not an element-aligned registered bank')
    module = record['module']
    root_names = {s['signal'] for s in record['accumulator_sources'] if s['module'] == module}
    constants = _constants(body)
    scopes = list(_loop_scopes(body))
    bank = re.escape(match['bank'])
    drivers = list(re.finditer(rf'\b{bank}\s*\[\s*(?P<sink>[^\[\];]+)\s*\]\s*=(?!=)\s*(?P<rhs>[^;]+);', body))
    if not drivers:
        raise UnsupportedCapture('No combinational bank driver found')

    words_by_sink = defaultdict(set)
    for driver in drivers:
        rhs = driver['rhs'].strip()
        if re.fullmatch(r"(?:\d+)?'(?:[sS]?[bBdDhHoO])?0+|0", rhs):
            continue
        source = re.fullmatch(rf'(?P<name>{_NAME})\s*(?P<indices>(?:\[[^\[\];]+\]\s*)+)', rhs)
        if not source or source['name'] not in root_names:
            raise UnsupportedCapture('Driver is not a direct raw accumulator word')

        loops = [(loop, end) for loop, end in scopes if loop.end() <= driver.start() < end]
        domain = {}
        space = 1
        for loop, _ in loops:
            lo = source_inspector.number(loop['lo'], constants)
            hi = source_inspector.number(loop['hi'], constants)
            if lo is None or hi is None or loop['var'] in domain:
                raise UnsupportedCapture('Loop bounds are not constant and distinct')
            end = hi + (loop['relation'] == '<=')
            if end <= lo:
                raise UnsupportedCapture('Empty or reversed loop range')
            domain[loop['var']] = range(lo, end)
            space *= end - lo
            if space > _MAX_STATIC_POINTS:
                raise UnsupportedCapture('Static loop enumeration exceeds the inspection limit')
        indices = re.findall(r'\[([^]]+)\]', source['indices'])
        packed = indices[-1].split('+:')
        word_width = constants.get('ACC_W', constants.get('ACC_WIDTH', 48))
        if len(packed) == 2:
            if len(indices) != 1 or source_inspector.number(packed[1], constants) != word_width:
                raise UnsupportedCapture('Packed selection is not one full accumulator word')
            indices = [packed[0]]
        region_start = loops[0][0].end() if loops else driver.start()
        expressions = _substitute_aliases([driver['sink'], *indices], body[region_start:driver.start()],
                                          domain.keys(), constants)
        for coordinate in product(*domain.values()):
            values = constants | dict(zip(domain, coordinate))
            resolved = [source_inspector.number(expr, values) for expr in expressions]
            if any(value is None or value < 0 for value in resolved):
                raise UnsupportedCapture('Source or destination index could not be evaluated')
            sink, *source_indices = resolved
            if len(packed) == 2:
                if source_indices[0] % word_width:
                    raise UnsupportedCapture('Packed word is not aligned')
                source_indices[0] //= word_width
            words_by_sink[sink].add((source['name'], *source_indices))
    if not words_by_sink:
        raise UnsupportedCapture('No raw accumulator words found')
    return max(map(len, words_by_sink.values())), len(words_by_sink)


def inspect_rtl(rtl_dir, max_words_per_capture=32):
    if type(max_words_per_capture) is not int or max_words_per_capture < 1:
        raise ValueError('max_words_per_capture must be a positive integer')
    rtl_dir = Path(rtl_dir)
    report = source_inspector.inspect_rtl(rtl_dir, minimum_words=max_words_per_capture + 1)
    issues = []
    review_required = []
    checked_partitions = []
    for record in report['issues'] + report['registered_partition_candidates']:
        if '[' not in record['destination']:
            issues.append(record | {'reason': 'Direct capture of a large raw accumulator bank'})
            continue
        raw = source_inspector.clean((rtl_dir / record['file']).read_text())
        module = re.search(r'\bmodule\s+' + re.escape(record['module']) + r'\b.*?\bendmodule\b', raw, re.S)
        try:
            if module is None:
                raise UnsupportedCapture('Source module could not be located')
            sources, sinks = _capture_bound(module[0], record)
        except UnsupportedCapture as error:
            review_required.append(record | {'reason': str(error)})
            continue
        measured = record | {'max_raw_words_per_sink': sources, 'registered_sinks': sinks}
        checked_partitions.append(measured)
        if sources > max_words_per_capture:
            issues.append(measured | {'reason': 'Raw words per registered capture exceed configured bound'})

    roots = report['accumulator_roots_examined']
    if not (issues or checked_partitions or review_required) and any(
        r['words'] is None or r['words'] > max_words_per_capture for r in roots
    ):
        review_required.append({'reason': 'Large raw accumulator bank found without a recognized capture shape'})
    affected = {r['module'] for r in issues + review_required if 'module' in r}
    affected.update(s['module'] for r in issues for s in r['accumulator_sources'])
    all_modules = set(report['affected_modules'] + report['protected_modules'])
    report.update(
        rule='BOUNDED_ACCUMULATOR_READOUT_CAPTURE',
        status='TRIGGERED' if issues else 'REVIEW_REQUIRED' if review_required else 'NO_TRIGGER',
        max_words_per_capture=max_words_per_capture,
        issues=issues,
        registered_partition_candidates=checked_partitions,
        review_required=review_required,
        affected_modules=sorted(affected),
        protected_modules=sorted(all_modules - affected),
        hint=(f'Bound each first readout register to at most {max_words_per_capture} raw accumulator words. '
              'Keep selection local across both data and control, and stage later merges. Verify sharded '
              'select fanout and RAM mapping after synthesis. ' + report['hint']),
        limitations=('Source heuristic for default parameters and braced constant loops. Unknown generated '
                     'mux shapes require independent review. No result proves physical locality, timing, '
                     'routability, or functional correctness.'),
    )
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('rtl_dir', type=Path)
    parser.add_argument('--max-words-per-capture', type=int, default=32)
    args = parser.parse_args()
    print(json.dumps(inspect_rtl(args.rtl_dir, args.max_words_per_capture), indent=2))
