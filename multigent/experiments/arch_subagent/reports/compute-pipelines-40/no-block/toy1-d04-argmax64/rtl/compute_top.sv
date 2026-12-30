module compute_top #(
    parameter int LANES = 64,
    parameter int ELEM_BITS = 16,
    parameter int TAG_BITS = 16,
    parameter int INDEX_BITS = 8,
    parameter int OUT_FIFO_DEPTH = 16
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         in_valid,
    output logic                         in_ready,
    input  logic [LANES*ELEM_BITS-1:0]   values_flat,
    input  logic [TAG_BITS-1:0]          in_tag,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic signed [ELEM_BITS-1:0]  out_max,
    output logic [INDEX_BITS-1:0]        out_index,
    output logic [TAG_BITS-1:0]          out_tag
);

    logic                         core_stall;
    logic                         in_fire;
    logic                         core_winner_valid;
    logic signed [ELEM_BITS-1:0]  core_winner_max;
    logic [INDEX_BITS-1:0]        core_winner_index;
    logic [TAG_BITS-1:0]          core_winner_tag;

    logic fifo_in_ready;

    assign core_stall = core_winner_valid && !fifo_in_ready;
    assign in_ready   = !core_stall && !rst;
    assign in_fire    = in_valid && in_ready && !rst;

    argmax64_core #(
        .LANES(LANES),
        .ELEM_BITS(ELEM_BITS),
        .TAG_BITS(TAG_BITS),
        .INDEX_BITS(INDEX_BITS)
    ) u_argmax64_core (
        .clk(clk),
        .rst(rst),
        .in_fire(in_fire),
        .in_values_flat(values_flat),
        .in_tag(in_tag),
        .stall_in(core_stall),
        .winner_valid(core_winner_valid),
        .winner_max(core_winner_max),
        .winner_index(core_winner_index),
        .winner_tag(core_winner_tag)
    );

    rv_result_fifo #(
        .ELEM_BITS(ELEM_BITS),
        .INDEX_BITS(INDEX_BITS),
        .TAG_BITS(TAG_BITS),
        .OUT_FIFO_DEPTH(OUT_FIFO_DEPTH)
    ) u_rv_result_fifo (
        .clk(clk),
        .rst(rst),
        .in_valid(core_winner_valid && !rst),
        .in_ready(fifo_in_ready),
        .in_max(core_winner_max),
        .in_index(core_winner_index),
        .in_tag(core_winner_tag),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_max(out_max),
        .out_index(out_index),
        .out_tag(out_tag)
    );

endmodule
