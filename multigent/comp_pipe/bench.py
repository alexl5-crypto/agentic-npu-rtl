"""Prepare source-bound comp_pipe measurements using the archived Vivado recipe."""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import time
from zipfile import ZipFile

from multigent.comp_pipe.study import save
from multigent.tools.process import run_process
from multigent.tools.vivado import digest, run_bundle, tcl_word

LIB = Path(__file__).resolve().parent
STUDY = LIB.parent/'experiments/arch_subagent'
VIVADO = os.environ.get('COMP_PIPE_VIVADO') or shutil.which('vivado') or '/tools/Xilinx/Vivado/2023.2/bin/vivado'
VERILATOR = Path(os.environ['VERILATOR_ROOT']) if os.environ.get('VERILATOR_ROOT') else None
TESTS = {
    'toy1-d04-argmax64': 'tb_argmax64',
    'b0001-06-gru': 'tb_gru_projection',
    'b0001-02-attention': 'tb_attention_score',
    'b0001-09-two-tower': 'tb_two_tower',
    'b0002-07-lstm': 'tb_lstm',
    'b0001-01-qkv': 'tb_qkv',
    'n12-04-compact32': 'tb_compact32',
    'n12-02-image-window3x3': 'tb_image_window3x3',
    'n12-10-byte-rle8': 'tb_byte_rle8',
    'n12-11-csr-spmv32x256': 'tb_csr_spmv',
}


def read(path: Path) -> dict:
    return json.loads(path.read_text())


def locate(case: str) -> tuple[Path, str, list]:
    rows = read(STUDY/'reports/design-status-20261214/rows.json')['rows']
    row = next(row for row in rows if row['design_id'] == case)
    record = STUDY/row['source']
    if not case.startswith('n12-'):
        record = STUDY/'data/trajectories'/f"{row['available_lineage']}.json"
    run = read(record)
    attempt = run['rounds'][0]['attempt']
    if not attempt.startswith('synthesis/'):
        attempt = 'synthesis/' + attempt
    evidence = STUDY/run['evidence']['path']
    if digest(evidence) != run['evidence']['sha256']:
        raise ValueError(f'Archived evidence changed for {case}')
    return evidence, attempt, row['selected_wns_ns']


def rtl_hashes(rtl: Path) -> dict[str, str]:
    return {str(p.relative_to(rtl)): digest(p) for p in sorted(rtl.rglob('*.sv'))}


def check_simulation(workspace: Path) -> None:
    config = read(workspace/'experiment.json')
    top = config.get('testbench', TESTS.get(config['case']))
    if not top:
        raise ValueError(f"No independent top-level testbench for {config['case']}")
    tb = LIB/'tests'/f'{top}.sv'
    out = workspace/'functional'
    out.mkdir(exist_ok=False)
    rtl = workspace/'rtl'
    files = rtl_hashes(rtl)
    if not files:
        raise ValueError('No assembled RTL')
    env = dict(os.environ, MAKEFLAGS='CXX=g++ LINK=g++ CFG_CXXFLAGS_PCH_I=-include PYTHON3=python3')
    local = VERILATOR / 'bin/verilator' if VERILATOR else None
    executable = str(local) if local and local.is_file() else shutil.which('verilator')
    if executable is None:
        raise FileNotFoundError('Put verilator on PATH or set VERILATOR_ROOT to its installation directory')
    build = run_process([
        executable, '--binary', '--timing', '-j', '6', '-CFLAGS', '-std=c++20',
        '-Wno-TIMESCALEMOD', '-Wno-fatal', '--top-module', top, '--Mdir', str(out/'obj'),
        str(tb), *(str(rtl/name) for name in files),
    ], cwd=out, timeout=300, text=True, capture_output=True, env=env)
    (out/'compile.log').write_text(build.stdout+build.stderr)
    build.check_returncode()
    run = run_process([str(out/'obj'/f'V{top}')], cwd=out, timeout=90, text=True, capture_output=True)
    (out/'run.log').write_text(run.stdout+run.stderr)
    run.check_returncode()
    if not re.search(r'^PASS\b', run.stdout, re.M):
        raise RuntimeError('Independent simulation returned no pass record')
    save(workspace/'verification.json', {
        'status': 'PASS', 'scope': 'Independent top-level arithmetic and transport simulation',
        'testbench': str(tb), 'testbench_sha256': digest(tb), 'rtl': files,
    })


def prepare(workspace: Path) -> Path:
    case = read(workspace/'experiment.json')['case']
    archive, attempt, reference = locate(case)
    verification = read(workspace/'verification.json')
    rtl = workspace/'rtl'
    files = rtl_hashes(rtl)
    if verification['status'] != 'PASS' or verification['rtl'] != files:
        raise ValueError('Physical inputs need exact matching functional verification')
    physical = workspace/'physical'
    physical.mkdir(exist_ok=False)
    shutil.copytree(rtl, physical/'rtl')
    with ZipFile(archive) as z:
        manifest = json.loads(z.read(f'{attempt}/manifest.json'))
        tcl = z.read(f'{attempt}/run.tcl').decode()
        if manifest['files'].get('constraints.xdc'):
            (physical/'constraints.xdc').write_bytes(z.read(f'{attempt}/constraints.xdc'))
    first = re.search(r'^read_verilog -sv .*$', tcl, re.M)
    if not first:
        raise ValueError('Archive tool script has no source list')
    tail = re.sub(r'^read_verilog -sv [^\n]*\n', '', tcl[first.start():], flags=re.M)
    commands = ''.join(f'read_verilog -sv {tcl_word("rtl/"+name)}\n' for name in files)
    (physical/'run.tcl').write_text(tcl[:first.start()] + commands + tail)
    manifest['files'] = {str(p.relative_to(physical)): digest(p) for p in physical.rglob('*') if p.is_file()}
    manifest['verification'] = verification
    save(physical/'manifest.json', manifest)
    primary = STUDY/'data/trajectories'/f'{case}.json'
    original_ppa = read(primary)['rounds'][0]['ppa'] if primary.is_file() else None
    first_unaided = (original_ppa or {}).get('wns_ns') if primary.is_file() else reference[0]
    save(workspace/'comparison.json', {'control_archive': str(archive),
         'control_attempt': attempt, 'historical_wns_ns': reference,
         'first_unaided_wns_ns': first_unaided,
         'treatment_manifest_sha256': digest(physical/'manifest.json')})
    return physical


@contextmanager
def physical_slot(workspace: Path):
    """Claim a shared physical tool slot across all arms of this campaign."""
    campaign = workspace.parents[2] if workspace.parents[1].name == 'runs' else workspace
    queue = campaign/'eda-slots'
    queue.mkdir(exist_ok=True)
    slots = int(os.environ.get('COMP_PIPE_EDA_SLOTS', '2'))
    if slots < 1 or slots > 4:
        raise ValueError('Select one to four Vivado workers for this host')
    while True:
        for index in range(slots):
            with (queue/f'{index}.lock').open('a') as slot:
                try:
                    fcntl.flock(slot, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    continue
                yield
                return
        time.sleep(15)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('verify', 'prepare', 'implement'))
    parser.add_argument('workspace', type=Path)
    args = parser.parse_args()
    workspace = args.workspace.resolve()
    if args.action == 'verify':
        check_simulation(workspace)
    elif args.action == 'prepare':
        print(prepare(workspace))
    else:
        with physical_slot(workspace):
            result = run_bundle(workspace/'physical', executable=VIVADO, timeout=28800)
        save(workspace/'physical-result.json', result)
        print(result['status'], result['metrics'])


if __name__ == '__main__':
    main()
