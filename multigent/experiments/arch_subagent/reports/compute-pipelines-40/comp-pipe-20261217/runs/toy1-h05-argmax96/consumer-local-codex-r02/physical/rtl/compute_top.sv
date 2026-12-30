module compute_top (
    input  logic                          clk,
    input  logic                          rst,
    input  logic                          in_valid,
    output logic                          in_ready,
    input  logic [1536-1:0]      values_flat,
    input  logic [16-1:0]              in_tag,
    output logic                          out_valid,
    input  logic                          out_ready,
    output logic signed [16-1:0]     out_max,
    output logic [8-1:0]            out_index,
    output logic [16-1:0]              out_tag
);
    cp_argmax_tree #(
        .LANES(96), .ELEM_BITS(16), .INDEX_BITS(8), .TAG_BITS(16),
        .USE_CREDITS(1), .OUT_FIFO_DEPTH(16)
    ) u_argmax (.*);
endmodule
