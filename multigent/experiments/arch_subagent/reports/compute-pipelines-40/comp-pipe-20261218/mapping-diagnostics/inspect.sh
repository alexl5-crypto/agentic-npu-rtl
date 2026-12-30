#!/bin/bash
set -eu
cd "$(dirname "$0")"
/tools/Xilinx/Vivado/2023.2/bin/vivado -mode batch -source conflicts.tcl -nojournal > tool.log 2>&1
python3 classify.py > summary.log
