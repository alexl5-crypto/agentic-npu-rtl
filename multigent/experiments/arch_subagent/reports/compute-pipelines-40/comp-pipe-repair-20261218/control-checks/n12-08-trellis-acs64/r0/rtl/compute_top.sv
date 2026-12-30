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

    localparam int STEP_CNT_W = $clog2(STEP_COUNT + 1);
    localparam logic [METRIC_W-1:0] MAX_METRIC = {METRIC_W{1'b1}};

    logic [STATE_COUNT*METRIC_W-1:0] metric_state_reg;
    logic [TAG_W-1:0]                job_tag_reg;
    logic                            job_active_reg;
    logic [STEP_CNT_W-1:0]           accepted_step_count_reg;
    logic [STEP_CNT_W-1:0]           retired_output_count_reg;

    logic                            out_hold_valid_reg;
    logic [STATE_COUNT*METRIC_W-1:0] out_metrics_reg;
    logic [STATE_COUNT-1:0]          out_decisions_reg;
    logic [STEP_W-1:0]               out_step_reg;
    logic [TAG_W-1:0]                out_job_tag_reg;

    logic [METRIC_W-1:0] new_metric_calc [0:STATE_COUNT-1];
    logic [STATE_COUNT-1:0] decision_calc;

    logic start_fire, in_fire, out_fire;

    integer s;
    integer p0, p1;
    logic [METRIC_W-1:0] m0, m1;
    logic [COST_W-1:0]   c0, c1;
    logic [METRIC_W:0]   sum0, sum1;
    logic [METRIC_W-1:0] a, b;

    always_comb begin
        for (s = 0; s < STATE_COUNT; s = s + 1) begin
            p0 = (s >> 1);
            p1 = (s >> 1) | (STATE_COUNT/2);

            m0 = metric_state_reg[p0*METRIC_W +: METRIC_W];
            m1 = metric_state_reg[p1*METRIC_W +: METRIC_W];
            c0 = in_costs[(2*s)*COST_W +: COST_W];
            c1 = in_costs[(2*s+1)*COST_W +: COST_W];

            sum0 = {1'b0, m0} + {{(METRIC_W+1-COST_W){1'b0}}, c0};
            sum1 = {1'b0, m1} + {{(METRIC_W+1-COST_W){1'b0}}, c1};

            a = sum0[METRIC_W] ? MAX_METRIC : sum0[METRIC_W-1:0];
            b = sum1[METRIC_W] ? MAX_METRIC : sum1[METRIC_W-1:0];

            if (a <= b) begin
                new_metric_calc[s] = a;
                decision_calc[s]   = 1'b0;
            end else begin
                new_metric_calc[s] = b;
                decision_calc[s]   = 1'b1;
            end
        end
    end

    always_comb begin
        start_ready = (!rst) && (!job_active_reg);
        in_ready    = (!rst) && job_active_reg && (accepted_step_count_reg < STEP_COUNT) &&
                      ((!out_hold_valid_reg) || out_ready);
        out_valid   = (!rst) && out_hold_valid_reg;
        busy        = (!rst) && job_active_reg;

        out_metrics   = out_metrics_reg;
        out_decisions = out_decisions_reg;
        out_step      = out_step_reg;
        out_job_tag   = out_job_tag_reg;

        start_fire = start_valid && start_ready && (!rst);
        in_fire    = in_valid && in_ready && (!rst);
        out_fire   = out_valid && out_ready && (!rst);
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            metric_state_reg         <= '0;
            job_tag_reg              <= '0;
            job_active_reg           <= 1'b0;
            accepted_step_count_reg  <= '0;
            retired_output_count_reg <= '0;

            out_hold_valid_reg       <= 1'b0;
            out_metrics_reg          <= '0;
            out_decisions_reg        <= '0;
            out_step_reg             <= '0;
            out_job_tag_reg          <= '0;
        end else begin
            if (start_fire) begin
                for (s = 0; s < STATE_COUNT; s = s + 1) begin
                    metric_state_reg[s*METRIC_W +: METRIC_W] <= start_metrics[s*METRIC_W +: METRIC_W];
                end
                job_tag_reg              <= job_tag;
                job_active_reg           <= 1'b1;
                accepted_step_count_reg  <= '0;
                retired_output_count_reg <= '0;
                out_hold_valid_reg       <= 1'b0;
            end else begin
                if (in_fire) begin
                    for (s = 0; s < STATE_COUNT; s = s + 1) begin
                        metric_state_reg[s*METRIC_W +: METRIC_W] <= new_metric_calc[s];
                        out_metrics_reg[s*METRIC_W +: METRIC_W]  <= new_metric_calc[s];
                    end
                    out_decisions_reg       <= decision_calc;
                    out_step_reg            <= accepted_step_count_reg[STEP_W-1:0];
                    out_job_tag_reg         <= job_tag_reg;
                    accepted_step_count_reg <= accepted_step_count_reg + 1'b1;
                end

                if (out_fire) begin
                    retired_output_count_reg <= retired_output_count_reg + 1'b1;
                end

                if (in_fire) begin
                    out_hold_valid_reg <= 1'b1;
                end else if (out_fire) begin
                    out_hold_valid_reg <= 1'b0;
                end

                if (out_fire && (out_step_reg == STEP_COUNT-1)) begin
                    job_active_reg <= 1'b0;
                end
            end
        end
    end

endmodule
