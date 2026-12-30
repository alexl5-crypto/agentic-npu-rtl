module control_fsm #(
    parameter int M      = 32,
    parameter int BLOCKS = 16,
    parameter int ROW_W  = 8,
    parameter int TAG_W  = 16
) (
    input  logic clk,
    input  logic rst,
    input  logic load_valid,
    input  logic start_valid,
    input  logic out_ready,
    input  logic engine_reduce_done,
    input  logic emit_done,
    output logic load_ready,
    output logic start_ready,
    output logic accept_start_pulse,
    output logic accept_load_pulse,
    output logic state_reduce,
    output logic state_emit,
    output logic busy
);

    typedef enum logic [1:0] {
        ST_IDLE   = 2'd0,
        ST_REDUCE = 2'd1,
        ST_EMIT   = 2'd2
    } state_t;

    state_t state_q, state_d;

    always_comb begin
        load_ready         = (state_q == ST_IDLE) && !rst;
        start_ready        = (state_q == ST_IDLE) && !load_valid && !rst;
        accept_load_pulse  = (state_q == ST_IDLE) && load_valid && !rst;
        accept_start_pulse = (state_q == ST_IDLE) && !load_valid && start_valid && !rst;

        state_reduce = (state_q == ST_REDUCE);
        state_emit   = (state_q == ST_EMIT);
        busy         = (state_q != ST_IDLE);

        state_d = state_q;
        unique case (state_q)
            ST_IDLE: begin
                if (accept_start_pulse) begin
                    state_d = ST_REDUCE;
                end
            end
            ST_REDUCE: begin
                if (engine_reduce_done) begin
                    state_d = ST_EMIT;
                end
            end
            ST_EMIT: begin
                if (emit_done) begin
                    state_d = ST_IDLE;
                end
            end
            default: state_d = ST_IDLE;
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state_q <= ST_IDLE;
        end else begin
            state_q <= state_d;
        end
    end

endmodule
