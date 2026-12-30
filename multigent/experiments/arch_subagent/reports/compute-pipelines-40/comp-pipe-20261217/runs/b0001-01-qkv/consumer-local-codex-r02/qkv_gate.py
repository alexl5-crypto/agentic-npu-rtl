"""Check QKV source scope and public admission-edge behavior before routing."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess


RUN = Path(__file__).resolve().parent
REFERENCE = Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs/b0001-01-qkv/fixed-source/physical/rtl')
TEST = RUN / 'tb_qkv_read_locality.sv'
TOOL_ROOT = Path('/home/alex/agentic-npu-rtl-team-20261120/.venv')
VERILATOR = TOOL_ROOT / 'lib/python3.12/site-packages/verilator'
TOP = 'b0001_01_qkv_top.sv'
ENGINE = 'qkv_gemm_engine.sv'
ARBITER = 'readout_arbiter.sv'
EDITABLE = {TOP, ENGINE, ARBITER}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def uncomment(source):
    return re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S)


def header(source):
    declaration = re.search(r'\bmodule\b.*?\);', uncomment(source), re.S)
    if not declaration:
        raise ValueError('Missing public QKV module declaration')
    return re.sub(r'\s+', '', declaration.group())


def source_guard(source):
    reference_files = {path.name for path in REFERENCE.glob('*.sv')}
    actual_files = {str(path.relative_to(source)) for path in source.rglob('*.sv')}
    if actual_files != reference_files:
        raise ValueError(f'RTL file set differs from parent: {sorted(actual_files ^ reference_files)}')
    for name in sorted(reference_files - EDITABLE):
        if digest(source / name) != digest(REFERENCE / name):
            raise ValueError(f'Out-of-scope source changed: {name}')
    top = (source / TOP).read_text()
    if header(top) != header((REFERENCE / TOP).read_text()):
        raise ValueError('Public QKV port or parameter declaration changed')
    if not re.search(r'\bbegin\s*:\s*g_eng\b', uncomment(top)) or not re.search(
        r'\bu_engine\s*\(', uncomment(top)
    ):
        raise ValueError('Missing g_eng[e].u_engine hierarchy for engine identity')
    engine = uncomment((source / ENGINE).read_text())
    arbiter = uncomment((source / ARBITER).read_text())
    if not re.search(r'\bcp_indexed_readout\b', engine) or not re.search(r'\bcp_credit_sink\b', arbiter):
        raise ValueError('Existing indexed-readout and response-credit blocks must remain')
    if re.search(r'\beng_busy\b', arbiter):
        raise ValueError('An engine-busy vector still enters the global request arbiter')


def run_logged(command, cwd, filename, env, timeout):
    with (cwd / filename).open('w') as stream:
        subprocess.run(command, cwd=cwd, env=env, stdout=stream, stderr=subprocess.STDOUT,
                       check=True, timeout=timeout)


def test(source, reference):
    files = sorted(source.glob('*.sv'))
    rtl_before = {path.name: digest(path) for path in files}
    test_before = digest(TEST)
    kind = 'reference' if reference else 'candidate'
    out = RUN / f'locality-{kind}-check'
    out.mkdir(exist_ok=False)
    env = dict(os.environ, VERILATOR_ROOT=str(VERILATOR),
               PATH=str(TOOL_ROOT / 'bin') + os.pathsep + os.environ['PATH'],
               MAKEFLAGS='CXX=g++ LINK=g++ CFG_CXXFLAGS_PCH_I=-include PYTHON3=python3')
    model = 'tb_qkv_read_locality'
    run_logged([
        str(VERILATOR / 'bin/verilator'), '--binary', '--timing', '-j', '4', '-CFLAGS', '-std=c++20',
        '-Wno-TIMESCALEMOD', '-Wno-fatal', '--top-module', model, '--Mdir', str(out / 'obj'),
        str(TEST), *(str(path) for path in files),
    ], out, 'compile.log', env, 180)
    run_logged([str(out / 'obj' / f'V{model}')], out, 'run.log', env, 60)
    log = (out / 'run.log').read_text()
    if not re.search(r'^PASS QKV locality:', log, re.M):
        raise ValueError('No passing admission-edge record in the local test log')
    if rtl_before != {path.name: digest(path) for path in files} or test_before != digest(TEST):
        raise ValueError('Test inputs changed during execution')
    (out / 'verification.json').write_text(json.dumps({
        'status': 'PASS', 'kind': kind, 'source_guard': not reference,
        'testbench': str(TEST), 'testbench_sha256': test_before, 'rtl': rtl_before,
    }, indent=2) + '\n')
    print(next(line for line in log.splitlines() if line.startswith('PASS QKV locality:')))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('rtl', nargs='?', type=Path, default=RUN / 'rtl')
    parser.add_argument('--reference', action='store_true', help='Run test against the intact parent RTL')
    args = parser.parse_args()
    source = REFERENCE if args.reference else args.rtl.resolve()
    if not args.reference:
        source_guard(source)
    test(source, args.reference)
