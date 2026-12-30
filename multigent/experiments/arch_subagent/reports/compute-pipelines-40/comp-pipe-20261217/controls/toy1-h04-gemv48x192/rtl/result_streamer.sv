module result_streamer #(
    parameter int M = 48
) (
    input  logic                      clk,
    input  logic                      rst,
    input  logic                      accept_start_i,
    input  logic [15:0]               job_tag_i,
    input  logic                      emit_active_i,
    input  logic [5:0]                emit_row_idx_i,
    input  logic signed [M*48-1:0]    row_values_i,
    input  logic                      out_ready_i,
    output logic                      out_valid_o,
    output logic signed [47:0]        out_value_o,
    output logic [7:0]                out_row_o,
    output logic [15:0]               out_job_tag_o,
    output logic                      emit_advance_o,
    output logic                      job_done_o
);

    logic [15:0] job_tag_q;

    always_ff @(posedge clk) begin
        if (rst) begin
            job_tag_q <= 16'd0;
        end else if (accept_start_i) begin
            job_tag_q <= job_tag_i;
        end
    end

    always_comb begin
        out_valid_o    = emit_active_i;
        out_value_o    = row_values_i[emit_row_idx_i*48 +: 48];
        out_row_o      = {2'b00, emit_row_idx_i};
        out_job_tag_o  = job_tag_q;

        emit_advance_o = emit_active_i && out_ready_i;
        job_done_o     = emit_advance_o && (emit_row_idx_i == (M-1));
    end

endmodule
