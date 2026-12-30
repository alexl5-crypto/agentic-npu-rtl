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

    logic               accept_load;
    logic               accept_start;
    logic               reduce_active;
    logic [4:0]         reduce_block_idx;
    logic               emit_active;
    logic [5:0]         emit_row_idx;
    logic               ctrl_emit_advance;
    logic               streamer_emit_advance;
    logic               job_done;

    logic [M*128-1:0]               weights_block;
    logic [127:0]                   vector_block;
    logic signed [M*48-1:0]         row_values;

    control_fsm #(
        .M(M),
        .BLOCKS(BLOCKS)
    ) u_control_fsm (
        .clk(clk),
        .rst(rst),
        .load_valid_i(load_valid),
        .start_valid_i(start_valid),
        .out_ready_i(out_ready),
        .load_ready_o(load_ready),
        .start_ready_o(start_ready),
        .accept_load_o(accept_load),
        .accept_start_o(accept_start),
        .reduce_active_o(reduce_active),
        .reduce_block_idx_o(reduce_block_idx),
        .emit_active_o(emit_active),
        .emit_row_idx_o(emit_row_idx),
        .emit_advance_o(ctrl_emit_advance),
        .job_done_i(job_done),
        .busy_o(busy)
    );

    operand_store #(
        .M(M),
        .K(K),
        .LANES(LANES),
        .BLOCKS(BLOCKS)
    ) u_operand_store (
        .clk(clk),
        .rst(rst),
        .accept_load_i(accept_load),
        .load_matrix_i(load_matrix),
        .load_row_i(load_row),
        .load_block_i(load_block),
        .load_data_i(load_data),
        .read_block_idx_i(reduce_block_idx),
        .weights_block_o(weights_block),
        .vector_block_o(vector_block)
    );

    gemv_core #(
        .M(M),
        .LANES(LANES)
    ) u_gemv_core (
        .clk(clk),
        .rst(rst),
        .start_i(accept_start),
        .reduce_active_i(reduce_active),
        .weights_block_i(weights_block),
        .vector_block_i(vector_block),
        .row_values_o(row_values)
    );

    result_streamer #(
        .M(M)
    ) u_result_streamer (
        .clk(clk),
        .rst(rst),
        .accept_start_i(accept_start),
        .job_tag_i(job_tag),
        .emit_active_i(emit_active),
        .emit_row_idx_i(emit_row_idx),
        .row_values_i(row_values),
        .out_ready_i(out_ready),
        .out_valid_o(out_valid),
        .out_value_o(out_value),
        .out_row_o(out_row),
        .out_job_tag_o(out_job_tag),
        .emit_advance_o(streamer_emit_advance),
        .job_done_o(job_done)
    );

endmodule
