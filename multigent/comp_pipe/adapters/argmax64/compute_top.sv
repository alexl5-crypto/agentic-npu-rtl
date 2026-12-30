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

    cp_argmax_tree #(
        .LANES(LANES),
        .ELEM_BITS(ELEM_BITS),
        .TAG_BITS(TAG_BITS),
        .INDEX_BITS(INDEX_BITS),
        .OUT_FIFO_DEPTH(OUT_FIFO_DEPTH)
    ) u_argmax (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_ready(in_ready),
        .values_flat(values_flat), .in_tag(in_tag), .out_valid(out_valid),
        .out_ready(out_ready), .out_max(out_max), .out_index(out_index),
        .out_tag(out_tag)
    );
endmodule
