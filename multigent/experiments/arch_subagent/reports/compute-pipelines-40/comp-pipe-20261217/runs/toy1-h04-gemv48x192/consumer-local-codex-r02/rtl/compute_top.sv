module compute_top #(
    parameter int M = 48,
    parameter int K = 192,
    parameter int LANES = 8,
    parameter int BLOCKS = 24
) (
    input  logic                clk,
    input  logic                rst,
    input  logic                load_valid,
    output logic                load_ready,
    input  logic                load_matrix,
    input  logic [7:0]          load_row,
    input  logic [7:0]          load_block,
    input  logic [127:0]        load_data,
    input  logic                start_valid,
    output logic                start_ready,
    input  logic [15:0]         job_tag,
    output logic                busy,
    output logic                out_valid,
    input  logic                out_ready,
    output logic signed [47:0]  out_value,
    output logic [7:0]          out_row,
    output logic [15:0]         out_job_tag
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
