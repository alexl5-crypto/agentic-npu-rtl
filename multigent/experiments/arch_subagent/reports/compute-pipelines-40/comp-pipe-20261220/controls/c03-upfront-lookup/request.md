Build synthesizable SystemVerilog for a runtime-loaded on-chip feature-vector cache.
An upstream gather scheduler supplies a logical bank and entry address. The cache returns
the exact stored128-bit feature tile and a16-bit query tag. The64 banks each contain256
independent runtime-writable words. This is an internal memory/gather primitive between
registered FPGA blocks, not an off-chip bandwidth or board-pin claim.

Top module compute_top, one clk and synchronous active-high rst. Exact ports:
input clk,rst,load_valid; output load_ready; input [5:0] load_bank;
input [7:0] load_addr; input [127:0] load_word;
input qry_valid; output qry_ready; input [5:0] qry_bank;
input [7:0] qry_addr; input [15:0] qry_tag;
output out_valid; input out_ready; output [127:0] out_word; output [15:0] out_tag.
Each channel transfers at a rising edge with valid&&ready&&!rst. Every accepted load
updates exactly the chosen whole word; last accepted load to that entry wins. All16384
entries and every stored bit are observable runtime state, not constants. Software only
loads when no accepted query remains outstanding and initializes an entry before querying.
If a load and query are presented together while idle, load must win: assert load_ready
and deassert qry_ready for that edge. A producer holds every unaccepted valid load/query
and its payload stable until accepted, except reset may withdraw it.

Return every accepted query exactly once, in acceptance order, with the latest accepted
loaded word at that logical bank/address and the original tag. Use a registered response:
output can only describe a query accepted at an earlier rising edge. While out_valid and
!out_ready, hold output valid, word and tag stable. Arbitrary finite output stalls and
independent input bubbles are legal. With load_valid=0 and out_ready=1, accept one query
every cycle continuously and retire one output per cycle after fill. Each accepted query
must be visible/consumable within1..8 rising edges under a continuously ready sink.
At most16 accepted queries may be outstanding. Choose the physical memory organization,
buffering and schedule; logical banks do not mandate physical partitions. Do not shrink
the table, remove bits, serialize the required ready-sink stream or tie data to constants.

Reset discards pending queries/responses, clears required control/valid state and prevents
valid output during reset or stale responses after release. Reset MUST retain the loaded
table, so software can query resident contents after reset without reloading. Load/query
transfers are prohibited during reset. Payload observed without valid is unspecified.

Target xcu280-fsvh2892-2L-e at500MHz, period2.000000000ns,0.10ns clock uncertainty,
and0.25ns delay on every non-clock input and output. Require completed legal routing,
setup/hold closure and no critical DRC violation. Hard ceilings:30000LUT,40000FF,
160RAMB36 equivalents,0DSP and0URAM. These are ceilings, not occupancy requirements.
Do not change clock, add timing exceptions or relax any public behavior/deadline/resource
requirement to obtain a pass. Independent verification checks every bank/address and data
bit, full-width random runtime writes/overwrites, tags, continuous traffic, bubbles,
prolonged output stalls, loader priority, in-flight reset and retained table contents.
