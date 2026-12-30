module compute_top #(
    parameter int M       = 32,
    parameter int K       = 128,
    parameter int LANES   = 8,
    parameter int BLOCKS  = 16,
    parameter int ROW_W   = 8,
    parameter int BLOCK_W = 8,
    parameter int TAG_W   = 16,
    parameter int ELEM_W  = 16,
    parameter int OUT_W   = 48
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         load_valid,
    output logic                         load_ready,
    input  logic                         load_matrix,
    input  logic [ROW_W-1:0]             load_row,
    input  logic [BLOCK_W-1:0]           load_block,
    input  logic [LANES*ELEM_W-1:0]      load_data,
    input  logic                         start_valid,
    output logic                         start_ready,
    input  logic [TAG_W-1:0]             job_tag,
    output logic                         busy,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic signed [OUT_W-1:0]      out_value,
    output logic [ROW_W-1:0]             out_row,
    output logic [TAG_W-1:0]             out_job_tag
);

    // The public service uses fixed groups of eight signed INT16 lanes.
    if (LANES != 8 || K != BLOCKS * LANES)
        initial $fatal(1, "Invalid GEMV geometry");
    cp_p2_gemv #(.ROWS(M), .BLOCKS(BLOCKS), .GROUP_SIZE(4)) u_projection (
        .clk, .rst, .load_valid, .load_ready, .load_matrix, .load_row,
        .load_block, .load_data, .start_valid, .start_ready, .job_tag,
        .busy, .out_valid, .out_ready, .out_value, .out_row, .out_job_tag
    );
endmodule
