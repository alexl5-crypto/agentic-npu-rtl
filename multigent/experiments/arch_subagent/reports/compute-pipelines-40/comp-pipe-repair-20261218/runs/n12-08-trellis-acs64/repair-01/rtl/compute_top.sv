module compute_top #(
    parameter int STATE_COUNT       = 64,
    parameter int STEP_COUNT        = 64,
    parameter int BRANCH_COUNT      = 128,
    parameter int METRIC_W          = 24,
    parameter int COST_W            = 8,
    parameter int TAG_W             = 16,
    parameter int STEP_W            = 6,
    parameter int OUTPUT_LATENCY_MAX = 16
) (
    input  logic                             clk,
    input  logic                             rst,

    input  logic                             start_valid,
    output logic                             start_ready,
    input  logic [STATE_COUNT*METRIC_W-1:0]  start_metrics,
    input  logic [TAG_W-1:0]                 job_tag,
    output logic                             busy,

    input  logic                             in_valid,
    output logic                             in_ready,
    input  logic [BRANCH_COUNT*COST_W-1:0]   in_costs,

    output logic                             out_valid,
    input  logic                             out_ready,
    output logic [STATE_COUNT*METRIC_W-1:0]  out_metrics,
    output logic [STATE_COUNT-1:0]           out_decisions,
    output logic [STEP_W-1:0]                out_step,
    output logic [TAG_W-1:0]                 out_job_tag
);

    cp_p3_trellis #(.N(STATE_COUNT),.MW(METRIC_W),.CW(COST_W),
       .TW(TAG_W),.SW(STEP_W)) core(.*);

endmodule
