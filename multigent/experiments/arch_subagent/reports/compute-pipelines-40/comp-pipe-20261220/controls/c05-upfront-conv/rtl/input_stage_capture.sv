module input_stage_capture #(
    parameter int LANE_COUNT   = 112,
    parameter int FILTER_COUNT = 4
) (
    input  logic         clk,
    input  logic         rst,
    input  logic         in_valid,
    input  logic [1791:0] q_flat_in,
    input  logic [7167:0] keys_flat_in,
    input  logic [15:0]  tag_in,
    output logic         s0_valid,
    output logic [1791:0] s0_q_flat,
    output logic [7167:0] s0_keys_flat,
    output logic [15:0]  s0_tag
);

    always_ff @(posedge clk) begin
        s0_q_flat   <= q_flat_in;
        s0_keys_flat <= keys_flat_in;
        s0_tag      <= tag_in;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            s0_valid <= 1'b0;
        end else begin
            s0_valid <= in_valid;
        end
    end

endmodule
