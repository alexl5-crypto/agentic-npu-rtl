module compute_top #(
    parameter int FEATURE_COUNT = 96,
    parameter int LANE_WIDTH    = 16,
    parameter int TAG_WIDTH     = 16,
    parameter int SUM_WIDTH     = 48,
    parameter int PIPE_STAGES   = 8
) (
    input  logic                                 clk,
    input  logic                                 rst,
    input  logic                                 in_valid,
    output logic                                 in_ready,
    input  logic [FEATURE_COUNT*LANE_WIDTH-1:0] a_flat,
    input  logic [FEATURE_COUNT*LANE_WIDTH-1:0] b_flat,
    input  logic [TAG_WIDTH-1:0]                in_tag,
    output logic                                 out_valid,
    input  logic                                 out_ready,
    output logic signed [SUM_WIDTH-1:0]         out_sum,
    output logic [TAG_WIDTH-1:0]                out_tag
);

    dot96_pipeline_core #(
        .FEATURE_COUNT(FEATURE_COUNT),
        .LANE_WIDTH   (LANE_WIDTH),
        .TAG_WIDTH    (TAG_WIDTH),
        .SUM_WIDTH    (SUM_WIDTH),
        .PIPE_STAGES  (PIPE_STAGES)
    ) u_core (
        .clk    (clk),
        .rst    (rst),
        .s_valid(in_valid),
        .s_ready(in_ready),
        .s_a_flat(a_flat),
        .s_b_flat(b_flat),
        .s_tag  (in_tag),
        .m_valid(out_valid),
        .m_ready(out_ready),
        .m_sum  (out_sum),
        .m_tag  (out_tag)
    );

endmodule
