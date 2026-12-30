module control_fsm #(
    parameter int M = 48,
    parameter int BLOCKS = 24
) (
    input  logic       clk,
    input  logic       rst,
    input  logic       load_valid_i,
    input  logic       start_valid_i,
    input  logic       out_ready_i,
    output logic       load_ready_o,
    output logic       start_ready_o,
    output logic       accept_load_o,
    output logic       accept_start_o,
    output logic       reduce_active_o,
    output logic [4:0] reduce_block_idx_o,
    output logic       emit_active_o,
    output logic [5:0] emit_row_idx_o,
    output logic       emit_advance_o,
    input  logic       job_done_i,
    output logic       busy_o
);

    typedef enum logic [1:0] {
        S_IDLE   = 2'b00,
        S_REDUCE = 2'b01,
        S_EMIT   = 2'b10
    } state_t;

    state_t      state_q, state_d;
    logic [4:0]  reduce_block_idx_q, reduce_block_idx_d;
    logic [5:0]  emit_row_idx_q, emit_row_idx_d;

    always_comb begin
        load_ready_o    = (state_q == S_IDLE);
        start_ready_o   = (state_q == S_IDLE) && !load_valid_i;

        accept_load_o   = load_valid_i  && load_ready_o  && !rst;
        accept_start_o  = start_valid_i && start_ready_o && !rst;

        reduce_active_o = (state_q == S_REDUCE);
        emit_active_o   = (state_q == S_EMIT);
        emit_advance_o  = (state_q == S_EMIT) && out_ready_i;

        busy_o = (state_q != S_IDLE);

        state_d            = state_q;
        reduce_block_idx_d = reduce_block_idx_q;
        emit_row_idx_d     = emit_row_idx_q;

        unique case (state_q)
            S_IDLE: begin
                reduce_block_idx_d = 5'd0;
                emit_row_idx_d     = 6'd0;
                if (accept_start_o) begin
                    state_d = S_REDUCE;
                end
            end

            S_REDUCE: begin
                if (reduce_block_idx_q == (BLOCKS-1)) begin
                    reduce_block_idx_d = 5'd0;
                    emit_row_idx_d     = 6'd0;
                    state_d            = S_EMIT;
                end else begin
                    reduce_block_idx_d = reduce_block_idx_q + 5'd1;
                end
            end

            S_EMIT: begin
                if (emit_advance_o) begin
                    if (job_done_i) begin
                        emit_row_idx_d = 6'd0;
                        state_d        = S_IDLE;
                    end else begin
                        emit_row_idx_d = emit_row_idx_q + 6'd1;
                    end
                end
            end

            default: begin
                state_d            = S_IDLE;
                reduce_block_idx_d = 5'd0;
                emit_row_idx_d     = 6'd0;
            end
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state_q            <= S_IDLE;
            reduce_block_idx_q <= 5'd0;
            emit_row_idx_q     <= 6'd0;
        end else begin
            state_q            <= state_d;
            reduce_block_idx_q <= reduce_block_idx_d;
            emit_row_idx_q     <= emit_row_idx_d;
        end
    end

    assign reduce_block_idx_o = reduce_block_idx_q;
    assign emit_row_idx_o     = emit_row_idx_q;

endmodule
