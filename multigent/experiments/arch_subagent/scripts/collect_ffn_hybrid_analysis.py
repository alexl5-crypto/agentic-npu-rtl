"""Package completed native diagnostics; exclude checkpoints and API artifacts."""
from __future__ import annotations

import csv
import hashlib
import json
from pathlib import Path
import zipfile

from probe_ffn_hybrid_mapping import ROOT, TRIALS, CASES
from extract_readout_locality import extract


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def number(report, label):
    for line in report.read_text().splitlines():
        fields = [s.strip() for s in line.split('|')]
        if len(fields) > 2 and fields[1] == label:
            return float(fields[2]) if '.' in fields[2] else int(fields[2])
    raise ValueError((report, label))


def main():
    destination = Path(__file__).resolve().parents[1] / 'reports/ffn-hybrid-failure-20261209'
    destination.mkdir(exist_ok=True)
    geometry = extract(ROOT / 'hybrid-placed')
    entries = {}
    summary = {'date_local': '2026-12-09', 'timezone': 'America/Chicago',
               'scope': 'Native diagnostics; no new full route or model/API calls',
               'lab_root': str(ROOT), 'jobs': [], 'files': {}}

    def include(path, name):
        if path.is_file():
            entries[name] = path
            summary['files'][name] = {'sha256': digest(path), 'bytes': path.stat().st_size}

    for case in CASES:
        folder = ROOT / case
        done = json.loads((folder / 'completion.json').read_text())
        assert done['return_code'] == 0, (case, done)
        manifest = json.loads((folder / 'manifest.json').read_text())
        assert all(digest(folder / f) == h for f, h in manifest['source_sha256'].items())
        job = {'case': case, **done}
        if case == 'ram-canonical':
            job['scope_clarification'] = 'Standalone diagnostic_bank top; see retained run.tcl'
        if (folder / 'utilization.rpt').exists():
            u = folder / 'utilization.rpt'
            job['mapping'] = {key: number(u, label) for key, label in {
                'luts': 'CLB LUTs*', 'lutram_luts': 'LUT as Distributed RAM',
                'bram_tiles': 'Block RAM Tile', 'dsps': 'DSPs'}.items()
                if not (case == 'ram-canonical' and key == 'lutram_luts')}
            if case == 'ram-canonical':
                job['mapping']['lutram_luts'] = 0
        summary['jobs'].append(job)
        for file in sorted(folder.rglob('*')):
            if file.is_file() and file.suffix in ('.sv', '.tcl', '.rpt', '.log', '.json', '.tsv', '.txt'):
                # This export stops at hierarchy pins; not a primitive endpoint dump.
                if file.name == 'huge-nets.tsv':
                    continue
                include(file, 'diagnostics/' + str(file.relative_to(ROOT)))

    summary['hybrid_geometry'] = {e: {k: v for k, v in values.items() if k != 'tiles'}
                                  for e, values in geometry['engines'].items()}
    with (ROOT / 'ffn-synth/mux-cells.tsv').open() as f:
        muxes = list(csv.DictReader(f, delimiter='\t'))
    summary['ffn_synthesis_muxf8'] = {
        'total': len(muxes), 'leaf_data_cells': sum('leaf_d_reg' in r['cell'] for r in muxes)}

    earlier = ROOT.parent / 'accum-readout-patchup-20261203/runs/b0001-03-gated-ffn/synthesis/av2-r2-p0-v0-attempt10'
    for name, folder in {
        'ffn-latest': TRIALS / 'runs/b0001-03-gated-ffn/r1/physical',
        'hybrid-latest': TRIALS / 'runs/b0002-10-hybrid/r4/physical',
        'ffn-earlier-legal': earlier}.items():
        for f in sorted(folder.iterdir()):
            if f.is_file() and f.suffix in ('.rpt', '.tcl', '.json', '.log'):
                include(f, 'implementations/' + name + '/' + f.name)
        for f in sorted((folder / 'rtl').glob('*.sv')):
            include(f, 'implementations/' + name + '/rtl/' + f.name)

    for name in ('probe_ffn_hybrid_mapping.py', 'extract_readout_locality.py', 'collect_ffn_hybrid_analysis.py'):
        include(Path(__file__).parent / name, 'scripts/' + name)
    with zipfile.ZipFile(destination / 'evidence.zip', 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for name, source in sorted(entries.items()):
            z.write(source, name)
    summary['archive_sha256'] = digest(destination / 'evidence.zip')
    (destination / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(json.dumps({'diagnostic_jobs': len(summary['jobs']), 'archived_files': len(entries),
                      'archive_bytes': (destination / 'evidence.zip').stat().st_size,
                      'summary': str(destination / 'summary.json')}))


if __name__ == '__main__':
    main()
