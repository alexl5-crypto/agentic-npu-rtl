module compute_top #(
    parameter int NUM_LANES = 32,
    parameter int LANE_WIDTH_BITS = 32,
    parameter int TAG_WIDTH_BITS = 16,
    parameter int MAX_INTERNAL_LATENCY_CYCLES = 24
) (
    input  logic                                         clk,
    input  logic                                         rst,
    input  logic                                         in_valid,
    output logic                                         in_ready,
    input  logic [NUM_LANES*LANE_WIDTH_BITS-1:0]          in_data,
    input  logic [NUM_LANES-1:0]                          in_keep,
    input  logic [TAG_WIDTH_BITS-1:0]                     in_tag,
    output logic                                         out_valid,
    input  logic                                         out_ready,
    output logic [NUM_LANES*LANE_WIDTH_BITS-1:0]          out_data,
    output logic [$clog2(NUM_LANES+1)-1:0]                out_count,
    output logic [TAG_WIDTH_BITS-1:0]                     out_tag
);
    cp_compact_tree #(
        .LANES(NUM_LANES),
        .LANE_W(LANE_WIDTH_BITS),
        .TAG_W(TAG_WIDTH_BITS)
    ) compactor (
        .clk, .rst, .in_valid, .in_ready, .in_data, .in_keep, .in_tag,
        .out_valid, .out_ready, .out_data, .out_count, .out_tag
    );
endmodule
