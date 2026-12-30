"""Verify the FFN row-bank-only rewrite and exercise actual parent/candidate top RTL."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import mkdtemp


HERE = Path(__file__).resolve().parent
CASE = HERE.parent
ENGINE = "gemm_engine.sv"
TOP = "b0001_03_gated_ffn_top"
FILES = {ENGINE, f"{TOP}.sv", "result_selector.sv", "gemm_pe.sv"}
VERILATOR_HOME = Path(
    "/home/alex/agentic-npu-rtl-team-20261120/.venv/lib/python3.12/site-packages/verilator"
)
VENV_BIN = VERILATOR_HOME.parents[3] / "bin"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def clear_comments(source):
    return re.sub(r"//[^\n]*|/\*.*?\*/", "", source, flags=re.S)


def compact(source):
    return re.sub(r"\s+", "", clear_comments(source))


def check_source(parent, candidate):
    assert {path.name for path in candidate.glob("*.sv")} == FILES, "RTL file set changed"
    for name in sorted(FILES - {ENGINE}):
        assert digest(candidate / name) == digest(parent / name), f"Protected source changed: {name}"
    source = compact(parent.joinpath(ENGINE).read_text())
    rewrite = compact(candidate.joinpath(ENGINE).read_text())
    reset = "for(c=0;c<GEMM_COLS;c++)beginread_row_reg[c]<='0;end"
    enabled = "for(c=0;c<GEMM_COLS;c++)beginread_row_reg[c]<=read_row_comb[c];end"
    assert source.count(reset) == source.count(enabled) == 1, "Parent does not match routed reference structure"
    reference_core = source.replace(reset, "").replace(enabled, "")
    bank = re.compile(
        r"always_ff@\(posedgeclk\)(?:begin(?::\w+)?)?"
        r"for\(int(?P<idx>\w+)=0;(?P=idx)<GEMM_COLS;(?:\+\+(?P=idx)|(?P=idx)\+\+|(?P=idx)=(?P=idx)\+1)\)"
        r"begin(?::\w+)?read_row_reg\[(?P=idx)\]<=read_row_comb\[(?P=idx)\];end(?:end)?"
    )
    for match in bank.finditer(rewrite):
        # Optional outer begin/end can be ambiguous when an adjacent declaration
        # follows. Compare both spellings to the exact remaining parent logic.
        end = match.end()
        ends = (end, end - 3) if match.group().endswith("endend") else (end,)
        if any(rewrite[:match.start()] + rewrite[i:] == reference_core for i in ends):
            assert rewrite.count("read_row_reg[") == 3, "Unexpected row payload reference or writer"
            return
    raise AssertionError("Unrecognized row-bank change. Inspect engine diff for changes beyond unconditional capture.")


def rename_for_miter(source, suffix):
    names = [TOP, "gemm_engine", "gemm_pe", "result_selector"]
    match = re.compile(r"\b(" + "|".join(names) + r")\b")
    return match.sub(lambda word: word[0] + suffix, source)


def run_miter(parent, candidate, output):
    sources = []
    for dirname, suffix in ((parent, "_parent"), (candidate, "_candidate")):
        for name in sorted(FILES):
            path = output / f"{Path(name).stem}{suffix}.sv"
            path.write_text(rename_for_miter(dirname.joinpath(name).read_text(), suffix))
            sources.append(str(path))
    executable = VERILATOR_HOME / "bin/verilator"
    env = dict(os.environ, VERILATOR_ROOT=str(VERILATOR_HOME), PATH=f"{VENV_BIN}:{os.environ['PATH']}")
    model_dir = Path(mkdtemp(prefix="model-", dir=output))
    cmd = [
        str(executable), "--binary", "--timing", "-Wno-fatal", "-CFLAGS", "-std=c++20", "-j", "2",
        "--Mdir", str(model_dir), "--top-module", "ffn_readout_tb",
        str(HERE / "ffn_readout_tb.sv"), *sources,
    ]
    with (output / "compile.log").open("w") as log:
        subprocess.run(cmd, cwd=output, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
    with (output / "run.log").open("w") as log:
        subprocess.run([str(model_dir / "Vffn_readout_tb")], cwd=output, stdout=log, stderr=subprocess.STDOUT, check=True)
    print((output / "run.log").read_text().strip())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("attempt", help="Attempt directory name, for example r01")
    parser.add_argument("--source-only", action="store_true")
    args = parser.parse_args()
    attempt = CASE / args.attempt
    parent = CASE / "inputs/routed-reference"
    candidate = attempt / "rtl"
    check_source(parent, candidate)
    output = HERE / args.attempt
    output.mkdir(exist_ok=True)
    capture = {name: digest(candidate / name) for name in sorted(FILES)}
    print("Protected sources and non-readout logic unchanged; only row payload capture is unconditional.")
    if not args.source_only:
        run_miter(parent, candidate, output)
    assert capture == {name: digest(candidate / name) for name in sorted(FILES)}, "Candidate changed while checking"
    result = {
        "rtl_sha256": capture,
        "source_check": "PASS",
        "focused_readout_miter": "NOT_RUN" if args.source_only else "PASS",
        "verification_scope": "Reduced 4x8 K4 actual RTL against routed parent, including sampled accumulator value and top-level handshakes. Full arithmetic not tested.",
    }
    (output / "readout-check.json").write_text(json.dumps(result, indent=2) + "\n")


if __name__ == "__main__":
    main()
