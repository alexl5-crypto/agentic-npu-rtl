module compute_top #(
    parameter int LANES       = 128,
    parameter int IN_W        = 16,
    parameter int PROD_W      = 32,
    parameter int ACC_W       = 48,
    parameter int TAG_W       = 16,
    parameter int PIPE_STAGES = 8
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         in_valid,
    output logic                         in_ready,
    input  logic [LANES*IN_W-1:0]        a_flat,
    input  logic [LANES*IN_W-1:0]        b_flat,
    input  logic [TAG_W-1:0]             in_tag,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic signed [ACC_W-1:0]      out_sum,
    output logic [TAG_W-1:0]             out_tag
);

    logic [LANES*PROD_W-1:0] prod_flat;

    mult128_signed16 #(
        .LANES (LANES),
        .IN_W  (IN_W),
        .PROD_W(PROD_W)
    ) u_mult128_signed16 (
        .a_flat   (a_flat),
        .b_flat   (b_flat),
        .prod_flat(prod_flat)
    );

    reduce128_int48_pipe #(
        .LANES      (LANES),
        .PROD_W     (PROD_W),
        .ACC_W      (ACC_W),
        .TAG_W      (TAG_W),
        .PIPE_STAGES(PIPE_STAGES)
    ) u_reduce128_int48_pipe (
        .clk      (clk),
        .rst      (rst),
        .in_valid (in_valid),
        .in_ready (in_ready),
        .prod_flat(prod_flat),
        .in_tag   (in_tag),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_sum  (out_sum),
        .out_tag  (out_tag)
    );

endmodule
