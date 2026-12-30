module result_streamer #(
    parameter int M     = 32,
    parameter int ROW_W = 8,
    parameter int OUT_W = 48,
    parameter int TAG_W = 16
) (
    input  logic                          clk,
    input  logic                          rst,
    input  logic                          enter_emit_pulse,
    input  logic signed [M*OUT_W-1:0]    accum_results,
    input  logic [TAG_W-1:0]             latched_job_tag,
    input  logic                          out_ready,
    output logic                          out_valid,
    output logic signed [OUT_W-1:0]      out_value,
    output logic [ROW_W-1:0]             out_row,
    output logic [TAG_W-1:0]             out_job_tag,
    output logic                          emit_done
);

    localparam int ROW_LAST = M - 1;

    assign emit_done = out_valid && out_ready && !rst && (out_row == ROW_W'(ROW_LAST));

    always_ff @(posedge clk) begin
        if (rst) begin
            out_valid   <= 1'b0;
            out_value   <= '0;
            out_row     <= '0;
            out_job_tag <= '0;
        end else if (enter_emit_pulse) begin
            out_valid   <= 1'b1;
            out_row     <= '0;
            out_value   <= accum_results[0 +: OUT_W];
            out_job_tag <= latched_job_tag;
        end else if (out_valid && out_ready) begin
            if (out_row == ROW_W'(ROW_LAST)) begin
                out_valid <= 1'b0;
            end else begin
                out_row     <= out_row + 1'b1;
                out_value   <= accum_results[((out_row + 1'b1) * OUT_W) +: OUT_W];
                out_job_tag <= latched_job_tag;
                out_valid   <= 1'b1;
            end
        end
    end

endmodule
