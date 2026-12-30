"""Record archived comparisons and current build states once per hour."""
import argparse
from datetime import datetime
from pathlib import Path
import time
from zoneinfo import ZoneInfo

from multigent.comp_pipe.bench import read


def outcome(folder):
    for receipt in (folder/'physical-result.json', folder/'physical/result.json'):
        if receipt.is_file():
            result = read(receipt)
            if result.get('metrics'):
                comparison = read(folder/'comparison.json')
                baseline, round_one = comparison['historical_wns_ns']
                baseline = comparison.get('first_unaided_wns_ns', baseline)
                wns = result['metrics']['wns_ns']
                delta = f'{wns-baseline:+.3f}' if baseline is not None else 'No unaided route'
                return [result['status'], f'{wns:+.3f}', delta, f'{wns-round_one:+.3f}']
            return [result['status'], '—', '—', '—']
    for name, label in (
        ('physical/vivado.log', 'Running Vivado'),
        ('physical/manifest.json', 'Physical inputs ready'),
        ('verification.json', 'Functional test passed'),
        ('rtl-generation.json', None),
        ('contract-review.json', None),
        ('profile-plan.json', None),
        ('selection-result.json', None),
    ):
        path = folder/name
        if path.is_file():
            return [label or read(path)['status'], '—', '—', '—']
    if (folder/'verify.log').is_file() and 'Traceback' in (folder/'verify.log').read_text():
        return ['Functional test or elaboration failed', '—', '—', '—']
    return ['Selecting or awaiting a retry', '—', '—', '—']


def report(root):
    now = datetime.now(ZoneInfo('America/Chicago')).strftime('%Y-%m-%d %H:%M %Z')
    lines = ['# Comp pipe experiment status', '', f'Checked {now}.', '',
             '| Case | Arm | Status | WNS (ns) | Δ vs archived baseline | Δ vs archived round one |',
             '|---|---|---|---:|---:|---:|']
    for folder in sorted(root.glob('runs/*/*')):
        if folder.is_dir():
            lines.append('| ' + ' | '.join([folder.parent.name, folder.name, *outcome(folder)]) + ' |')
    temp = root/'STATUS.tmp'
    temp.write_text('\n'.join(lines)+'\n')
    temp.replace(root/'STATUS.md')
    with (root/'poll.log').open('a') as log:
        log.write(f'{now} refreshed STATUS.md\n')


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root', type=Path)
    parser.add_argument('--watch', action='store_true')
    args = parser.parse_args()
    report(args.root)
    if args.watch:
        while not (args.root/'monitor-stop').exists():
            time.sleep(3600)
            report(args.root)
