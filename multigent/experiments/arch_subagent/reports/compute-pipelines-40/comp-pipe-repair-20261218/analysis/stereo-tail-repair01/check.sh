#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
VENV=/home/alex/agentic-npu-rtl-team-20261120/.venv
export PATH="$VENV/bin:$PATH"
export VERILATOR_ROOT="$VENV/lib/python3.12/site-packages/verilator"
export MAKEFLAGS="CXX=g++ LINK=g++ CFG_CXXFLAGS_PCH_I=-include PYTHON3=python3"
src=${1:-archive}
"$VERILATOR_ROOT/bin/verilator" --binary --timing -j 5 -CFLAGS -std=c++20 -Wno-TIMESCALEMOD -Wno-fatal --top-module tb_stereo_tail --Mdir "obj-$src" "$src"/*.sv tb_stereo_tail.sv > "compile-$src.log" 2>&1
ulimit -c 0
"./obj-$src/Vtb_stereo_tail" > "run-$src.log" 2>&1
