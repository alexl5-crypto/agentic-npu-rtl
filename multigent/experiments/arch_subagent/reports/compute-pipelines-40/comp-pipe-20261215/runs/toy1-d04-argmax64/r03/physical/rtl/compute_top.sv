module compute_top #(
    parameter int LANES = 64,
    parameter int ELEM_BITS = 16,
    parameter int TAG_BITS = 16,
    parameter int INDEX_BITS = 8,
    parameter int OUT_FIFO_DEPTH = 16,
    parameter bit USE_CREDITS = 1'b1
) (
    input  logic clk,
    input  logic rst,
    input  logic in_valid,
    output logic in_ready,
    input  logic [1023:0] values_flat,
    input  logic [15:0] in_tag,
    output logic out_valid,
    input  logic out_ready,
    output logic signed [15:0] out_max,
    output logic [7:0] out_index,
    output logic [15:0] out_tag
);

    // Frozen-contract legality constraints.
    localparam int _LEGAL_LANES          = (LANES == 64) ? 1 : -1;
    localparam int _LEGAL_ELEM_BITS      = (ELEM_BITS == 16) ? 1 : -1;
    localparam int _LEGAL_TAG_BITS       = (TAG_BITS == 16) ? 1 : -1;
    localparam int _LEGAL_INDEX_BITS     = (INDEX_BITS == 8) ? 1 : -1;
    localparam int _LEGAL_FIFO_DEPTH     = (OUT_FIFO_DEPTH == 16) ? 1 : -1;
    localparam int _LEGAL_USE_CREDITS    = (USE_CREDITS == 1'b1) ? 1 : -1;

    cp_argmax_tree #(
        .LANES(LANES),
        .ELEM_BITS(ELEM_BITS),
        .TAG_BITS(TAG_BITS),
        .INDEX_BITS(INDEX_BITS),
        .OUT_FIFO_DEPTH(OUT_FIFO_DEPTH),
        .USE_CREDITS(USE_CREDITS)
    ) u_argmax_tree (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .values_flat(values_flat),
        .in_tag(in_tag),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_max(out_max),
        .out_index(out_index),
        .out_tag(out_tag)
    );

endmodule
