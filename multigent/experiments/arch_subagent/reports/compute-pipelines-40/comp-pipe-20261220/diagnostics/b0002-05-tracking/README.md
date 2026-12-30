# Batch 2 tracking control failed arithmetic

The unchanged archived RTL failed the same full-size Verilator test used for the block design. The log shows engine 0 at row 0, column 1 returning **−4,620,189,696** instead of **−4,243,062,784**. The original Vivado result of −0.195 ns was measured on this incorrect design. Keep it as historical context and use a corrected control for a matched comparison.

## Why the answer is wrong

In [gemm_engine.sv](rtl/gemm_engine.sv), both sets of operand banks read the same depth index each cycle. Lines 209–222 send the words straight to the array. Inside the array, A takes one cycle per column to move right. B takes one cycle per row to move down. The valid signal waits for both distances, arriving after row plus column clocks. To multiply the matching terms, row r of A must start r clocks late and column c of B must start c clocks late. Those delays are missing.

At row 0, column 1, A takes one cycle to arrive and B takes zero. By the time the PE is told to accumulate the first term, B has already advanced to index 1. The last bank word remains at its output when issuing ends, so the PE drops the first B value, 4,469, and counts the last one, 15,978, twice. All A values in row 0 are −32,768. The resulting error is −32,768 × (15,978 − 4,469) = −377,126,912, exactly the observed error. [predict.py](predict.py) reproduces the numbers independently.

A separate issue follows from the request timing in [result_read_mux.sv](rtl/result_read_mux.sv). With a simultaneous valid read of the completed job and a new clearing start, the old result can be cleared on the first clock after acceptance. The selection leaf samples a clock later. The archived test stopped at the arithmetic failure before exercising this case. The [matched reference](../../runs/b0002-05-tracking/control-fixed/guide.txt) moves clear and the first issue by one clock within the existing compute window so the old value is sampled safely.

The [source hashes](source-check.json) identify the archive, exact RTL and testbench. The [failure log](functional/run.log) records the first divergence. No physical implementation was launched from this diagnostic.

## Corrected no-block comparison

The [corrected control](../../runs/b0002-05-tracking/control-fixed/control-fix.diff) passed the [unchanged full-size bench](../../runs/b0002-05-tracking/control-fixed/verification.json). The [simulation log](../../runs/b0002-05-tracking/control-fixed/functional/run.log) records all 4,608 coordinates, 4,625 replies and 313 output stall cycles. Completion remained at 196 clocks and read latency at 12. The correction keeps the original PE and 4 × 4 readout leaves. It removes the two fixed SLR hints so both trial arms use automatic placement. Measure any new timing difference against this corrected implementation.
