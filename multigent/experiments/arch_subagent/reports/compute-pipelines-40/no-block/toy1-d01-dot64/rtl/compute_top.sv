module compute_top #(
    parameter int LANE_COUNT  = 64,
    parameter int LANE_WIDTH  = 16,
    parameter int TAG_WIDTH   = 12,
    parameter int SUM_WIDTH   = 48,
    parameter int PIPE_STAGES = 8
) (
    input  logic                                clk,
    input  logic                                rst,
    input  logic                                in_valid,
    output logic                                in_ready,
    input  logic [LANE_COUNT*LANE_WIDTH-1:0]    a_flat,
    input  logic [LANE_COUNT*LANE_WIDTH-1:0]    b_flat,
    input  logic [TAG_WIDTH-1:0]                in_tag,
    output logic                                out_valid,
    input  logic                                out_ready,
    output logic signed [SUM_WIDTH-1:0]         out_sum,
    output logic [TAG_WIDTH-1:0]                out_tag
);

    dotp64_elastic_core #(
        .LANE_COUNT (LANE_COUNT),
        .LANE_WIDTH (LANE_WIDTH),
        .TAG_WIDTH  (TAG_WIDTH),
        .SUM_WIDTH  (SUM_WIDTH),
        .PIPE_STAGES(PIPE_STAGES)
    ) u_core (
        .clk      (clk),
        .rst      (rst),
        .in_valid (in_valid),
        .in_ready (in_ready),
        .a_flat   (a_flat),
        .b_flat   (b_flat),
        .in_tag   (in_tag),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_sum  (out_sum),
        .out_tag  (out_tag)
    );

endmodule
