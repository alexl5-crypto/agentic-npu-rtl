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

    logic                                 accept_start_pulse;
    logic                                 accept_load_pulse;
    logic                                 state_reduce;
    logic                                 state_emit;
    logic                                 engine_reduce_done;
    logic                                 emit_done;
    logic [((BLOCKS>1)?$clog2(BLOCKS):1)-1:0] reduce_block_idx;
    logic [M*LANES*ELEM_W-1:0]            w_block_rows;
    logic [LANES*ELEM_W-1:0]              x_block;
    logic signed [M*OUT_W-1:0]            accum_results;

    logic [TAG_W-1:0]                     latched_job_tag;
    logic                                 state_emit_d;
    logic                                 enter_emit_pulse;

    always_ff @(posedge clk) begin
        if (rst) begin
            latched_job_tag <= '0;
            state_emit_d    <= 1'b0;
        end else begin
            state_emit_d <= state_emit;
            if (accept_start_pulse) begin
                latched_job_tag <= job_tag;
            end
        end
    end

    assign enter_emit_pulse = state_emit & ~state_emit_d;

    control_fsm #(
        .M(M),
        .BLOCKS(BLOCKS),
        .ROW_W(ROW_W),
        .TAG_W(TAG_W)
    ) u_control_fsm (
        .clk(clk),
        .rst(rst),
        .load_valid(load_valid),
        .start_valid(start_valid),
        .out_ready(out_ready),
        .engine_reduce_done(engine_reduce_done),
        .emit_done(emit_done),
        .load_ready(load_ready),
        .start_ready(start_ready),
        .accept_start_pulse(accept_start_pulse),
        .accept_load_pulse(accept_load_pulse),
        .state_reduce(state_reduce),
        .state_emit(state_emit),
        .busy(busy)
    );

    state_loader #(
        .M(M),
        .K(K),
        .LANES(LANES),
        .BLOCKS(BLOCKS),
        .ROW_W(ROW_W),
        .BLOCK_W(BLOCK_W),
        .ELEM_W(ELEM_W)
    ) u_state_loader (
        .clk(clk),
        .rst(rst),
        .accept_load_pulse(accept_load_pulse),
        .load_matrix(load_matrix),
        .load_row(load_row),
        .load_block(load_block),
        .load_data(load_data),
        .reduce_block_idx(reduce_block_idx),
        .w_block_rows(w_block_rows),
        .x_block(x_block)
    );

    gemv_engine #(
        .M(M),
        .LANES(LANES),
        .ELEM_W(ELEM_W),
        .OUT_W(OUT_W),
        .BLOCKS(BLOCKS)
    ) u_gemv_engine (
        .clk(clk),
        .rst(rst),
        .accept_start_pulse(accept_start_pulse),
        .state_reduce(state_reduce),
        .w_block_rows(w_block_rows),
        .x_block(x_block),
        .reduce_block_idx(reduce_block_idx),
        .engine_reduce_done(engine_reduce_done),
        .accum_results(accum_results)
    );

    result_streamer #(
        .M(M),
        .ROW_W(ROW_W),
        .OUT_W(OUT_W),
        .TAG_W(TAG_W)
    ) u_result_streamer (
        .clk(clk),
        .rst(rst),
        .enter_emit_pulse(enter_emit_pulse),
        .accum_results(accum_results),
        .latched_job_tag(latched_job_tag),
        .out_ready(out_ready),
        .out_valid(out_valid),
        .out_value(out_value),
        .out_row(out_row),
        .out_job_tag(out_job_tag),
        .emit_done(emit_done)
    );

endmodule
