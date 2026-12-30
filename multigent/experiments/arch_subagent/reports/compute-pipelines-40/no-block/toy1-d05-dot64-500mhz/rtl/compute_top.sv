module compute_top #(
    parameter int LANES       = 64,
    parameter int LANE_W      = 16,
    parameter int TAG_W       = 16,
    parameter int SUM_W       = 48,
    parameter int PIPE_STAGES = 8
) (
    input  logic                          clk,
    input  logic                          rst,
    input  logic                          in_valid,
    output logic                          in_ready,
    input  logic [LANES*LANE_W-1:0]       a_flat,
    input  logic [LANES*LANE_W-1:0]       b_flat,
    input  logic [TAG_W-1:0]              in_tag,
    output logic                          out_valid,
    input  logic                          out_ready,
    output logic signed [SUM_W-1:0]       out_sum,
    output logic [TAG_W-1:0]              out_tag
);

    logic                    core_s_ready;
    logic                    core_m_valid;
    logic signed [SUM_W-1:0] core_m_sum;
    logic [TAG_W-1:0]        core_m_tag;

    dotp64_pipeline_core #(
        .LANES(LANES),
        .LANE_W(LANE_W),
        .TAG_W(TAG_W),
        .SUM_W(SUM_W),
        .PIPE_STAGES(PIPE_STAGES)
    ) u_core (
        .clk    (clk),
        .rst    (rst),
        .s_valid(in_valid && !rst),
        .s_ready(core_s_ready),
        .s_a_flat(a_flat),
        .s_b_flat(b_flat),
        .s_tag  (in_tag),
        .m_valid(core_m_valid),
        .m_ready(out_ready && !rst),
        .m_sum  (core_m_sum),
        .m_tag  (core_m_tag)
    );

    assign in_ready  = core_s_ready && !rst;
    assign out_valid = core_m_valid && !rst;
    assign out_sum   = core_m_sum;
    assign out_tag   = core_m_tag;

endmodule
