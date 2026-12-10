"""Summarize the diagnostic hybrid placed-cell export, without opening Vivado.

DSP and SLICE coordinates are separate grids. Spans are site-index extents,
not wire lengths, delays, or micrometres. Count DSP48E2 macros exactly once.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import csv
import json
from pathlib import Path
import re
from statistics import median


def bbox(points):
    return [min(x for x, y in points), max(x for x, y in points),
            min(y for x, y in points), max(y for x, y in points)]


def extract(folder: Path, tile_rows=4, tile_cols=4):
    if tile_rows < 1 or tile_cols < 1:
        raise ValueError('Readout source group dimensions must be positive')
    sources = defaultdict(dict)
    leaves = defaultdict(list)
    stages = defaultdict(Counter)
    with (folder / 'cells.tsv').open() as f:
        for row in csv.DictReader(f, delimiter='\t'):
            name, ref, site, slr = (row[k] for k in ('cell', 'ref_name', 'site', 'slr'))
            engine = re.match(r'G_GEMM\[(\d+)\]\.u_gemm_engine/', name)
            if not engine:
                continue
            e = int(engine[1])
            coord = re.fullmatch(r'(?:DSP48E2|SLICE)_X(\d+)Y(\d+)', site)
            if not coord:
                continue
            xy = (int(coord[1]), int(coord[2]))
            pe = re.search(r'G_PE_ROW\[(\d+)\]\.G_PE_COL\[(\d+)\]', name)
            if ref == 'DSP48E2' and pe:
                sources[e][(int(pe[1]), int(pe[2]))] = xy
            leaf = re.search(r'col_stage_data_reg\[0\]\[(\d+)\]\[(\d+)\]', name)
            if leaf is None:
                leaf = re.search(r'leaf_stage_data_reg\[(\d+)\]\[(\d+)\]', name)
            if ref.startswith('FD') and leaf:
                leaves[e, int(leaf[1]), int(leaf[2])].append(xy)
            col = re.search(r'col_stage_data_reg\[(\d+)\]', name)
            row_stage = re.search(r'row_stage_data_reg\[(\d+)\]', name)
            stage = None
            if leaf and 'leaf_stage_data_reg' in name:
                stage = 'leaf'
            elif col:
                stage = 'col' + col[1]
            elif row_stage:
                stage = 'row' + row_stage[1]
            elif 'read_row_tile_pipe' in name or 'read_col_tile_pipe' in name:
                stage = 'metadata'
            elif 'read_data_s48_reg' in name:
                stage = 'final_scalar'
            if stage:
                stages[e, stage][ref, slr] += 1
    result = {'coordinate_note': __doc__.split('\n\n')[1].strip(),
              'source_group_rows': tile_rows, 'source_group_cols': tile_cols, 'engines': {}}
    for e, pe_sites in sorted(sources.items()):
        engine_bbox = bbox(pe_sites.values())
        tile_sources = defaultdict(list)
        for (r, c), xy in pe_sites.items():
            tile_sources[r // tile_rows, c // tile_cols].append(xy)
        tiles = []
        for (r, c), points in sorted(tile_sources.items()):
            bounds = bbox(points)
            ff_sites = leaves[e, r, c]
            tiles.append({'tile': [r, c], 'source_count': len(points), 'dsp_bbox': bounds,
                          'dsp_x_span': bounds[1] - bounds[0] + 1,
                          'dsp_y_span': bounds[3] - bounds[2] + 1,
                          'leaf_ff_count': len(ff_sites),
                          'leaf_slice_bbox': bbox(ff_sites) if ff_sites else None})
        result['engines'][str(e)] = {
            'engine_bbox': engine_bbox, 'dsp_count': len(pe_sites), 'tile_count': len(tiles),
            'median_dsp_x_span': median(t['dsp_x_span'] for t in tiles),
            'median_dsp_y_span': median(t['dsp_y_span'] for t in tiles),
            'half_width_or_more_tiles': sum(2*t['dsp_x_span'] >= engine_bbox[1]-engine_bbox[0]+1 for t in tiles),
            'half_height_or_more_tiles': sum(2*t['dsp_y_span'] >= engine_bbox[3]-engine_bbox[2]+1 for t in tiles),
            'tiles': tiles}
    placement = [{'engine': e, 'stage': stage,
                  'cells': [{'ref': ref, 'slr': slr, 'count': n}
                            for (ref, slr), n in sorted(counts.items())]}
                 for (e, stage), counts in sorted(stages.items())]
    (folder / 'tile-locality.json').write_text(json.dumps(result, indent=2) + '\n')
    (folder / 'readout-stage-placement.json').write_text(json.dumps(placement, indent=2) + '\n')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path, help='Folder containing cells.tsv')
    parser.add_argument('--tile-rows', type=int, default=4, help='Actual RTL first-gather row extent')
    parser.add_argument('--tile-cols', type=int, default=4, help='Actual RTL first-gather column extent')
    args = parser.parse_args()
    summary = extract(args.folder, args.tile_rows, args.tile_cols)
    print(json.dumps({e: {k: v for k, v in s.items() if k != 'tiles'}
                      for e, s in summary['engines'].items()}, indent=2))
