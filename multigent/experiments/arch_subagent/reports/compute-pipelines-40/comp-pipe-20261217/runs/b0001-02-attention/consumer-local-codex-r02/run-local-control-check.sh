#!/usr/bin/env bash
set -euo pipefail

arm_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
parent_rtl="/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs/b0001-02-attention/staged-readout/rtl"
candidate_rtl="$arm_dir/rtl"
tool_env=/home/alex/agentic-npu-rtl-team-20261120/.venv
export VERILATOR_ROOT="$tool_env/lib/python3.12/site-packages/verilator"
export PATH="$tool_env/bin:$PATH"
export MAKEFLAGS='CXX=g++ LINK=g++ CFG_CXXFLAGS_PCH_I=-include PYTHON3=python3'

# Work from an exact copy of the candidate checked by the source gate.
shopt -s nullglob
parent_sources=("$parent_rtl/"*.sv)
candidate_sources=("$candidate_rtl/"*.sv)
if (( ${#candidate_sources[@]} != ${#parent_sources[@]} )); then
    printf 'Candidate and parent source sets differ\n' >&2
    exit 1
fi
for source in "${parent_sources[@]}"; do
    name=${source##*/}
    if [[ $name != attention_score_engine.sv ]]; then
        cmp -- "$source" "$candidate_rtl/$name"
    fi
done
candidate_engine="$candidate_rtl/attention_score_engine.sv"
if [[ ! -f $candidate_engine ]] || cmp -s -- "$parent_rtl/attention_score_engine.sv" "$candidate_engine"; then
    printf 'Candidate must change attention_score_engine.sv\n' >&2
    exit 1
fi

mkdir -p -- "$arm_dir/local-control-check"
run_dir=$(mktemp -d "$arm_dir/local-control-check/run.XXXXXX")
mkdir -- "$run_dir/rtl"
cp -- "${candidate_sources[@]}" "$run_dir/rtl/"
cp -- "$arm_dir/tb_attention_local_control.sv" "$run_dir/"
printf 'Local control verification artifacts in %s\n' "$run_dir"
cd -- "$run_dir"
sha256sum -- rtl/*.sv tb_attention_local_control.sv > sources.sha256

for pipe_stages in 1 3; do
    obj_dir="obj-${pipe_stages}"
    "$VERILATOR_ROOT/bin/verilator" --binary --timing -j 4 -CFLAGS -std=c++20 \
        -Wno-TIMESCALEMOD -Wno-fatal --top-module tb_attention_local_control \
        "-GMAC_PIPE_STAGES=$pipe_stages" --Mdir "$obj_dir" \
        tb_attention_local_control.sv rtl/*.sv > "compile-${pipe_stages}.log" 2>&1
    "./$obj_dir/Vtb_attention_local_control" | tee "run-${pipe_stages}.log"
    rg -q '^PASS attention local control ' "run-${pipe_stages}.log"
done
for source in "${candidate_sources[@]}"; do
    cmp -- "rtl/${source##*/}" "$source"
done
