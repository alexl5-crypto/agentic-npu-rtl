module compute_top #(
    parameter int STATE_COUNT        = 64,
    parameter int STEP_COUNT         = 64,
    parameter int BRANCH_COUNT       = 128,
    parameter int METRIC_W           = 24,
    parameter int COST_W             = 8,
    parameter int TAG_W              = 16,
    parameter int STEP_W             = 6,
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

    localparam int STEP_CNT_W      = $clog2(STEP_COUNT + 1);
    localparam int HALF_STATE      = STATE_COUNT / 2;
    localparam int BANK_COUNT      = 4;
    localparam int STATES_PER_BANK = STATE_COUNT / BANK_COUNT;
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
    logic [BANK_COUNT-1:0] in_fire_bank;

    genvar gs;
    generate
        for (gs = 0; gs < STATE_COUNT; gs = gs + 1) begin : g_lane
            localparam int P0 = (gs >> 1);
            localparam int P1 = (gs >> 1) + HALF_STATE;

            logic [METRIC_W-1:0] prev0;
            logic [METRIC_W-1:0] prev1;
            logic [COST_W-1:0]   cost0;
            logic [COST_W-1:0]   cost1;
            logic [METRIC_W:0]   sum0;
            logic [METRIC_W:0]   sum1;
            logic [METRIC_W-1:0] sat0;
            logic [METRIC_W-1:0] sat1;
            logic                choose_p0;

            assign prev0 = metric_state_reg[P0*METRIC_W +: METRIC_W];
            assign prev1 = metric_state_reg[P1*METRIC_W +: METRIC_W];
            assign cost0 = in_costs[(2*gs)*COST_W +: COST_W];
            assign cost1 = in_costs[(2*gs+1)*COST_W +: COST_W];

            assign sum0 = {1'b0, prev0} + {{(METRIC_W+1-COST_W){1'b0}}, cost0};
            assign sum1 = {1'b0, prev1} + {{(METRIC_W+1-COST_W){1'b0}}, cost1};

            assign sat0 = sum0[METRIC_W] ? MAX_METRIC : sum0[METRIC_W-1:0];
            assign sat1 = sum1[METRIC_W] ? MAX_METRIC : sum1[METRIC_W-1:0];

            assign choose_p0         = (sat0 <= sat1);
            assign new_metric_calc[gs] = choose_p0 ? sat0 : sat1;
            assign decision_calc[gs] = choose_p0 ? 1'b0 : 1'b1;
        end
    endgenerate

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

        in_fire_bank[0] = in_fire;
        in_fire_bank[1] = in_fire;
        in_fire_bank[2] = in_fire;
        in_fire_bank[3] = in_fire;
    end

    integer s;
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
                if (in_fire_bank[0]) begin
                    for (s = 0; s < STATES_PER_BANK; s = s + 1) begin
                        metric_state_reg[s*METRIC_W +: METRIC_W] <= new_metric_calc[s];
                        out_metrics_reg[s*METRIC_W +: METRIC_W]  <= new_metric_calc[s];
                    end
                end

                if (in_fire_bank[1]) begin
                    for (s = STATES_PER_BANK; s < 2*STATES_PER_BANK; s = s + 1) begin
                        metric_state_reg[s*METRIC_W +: METRIC_W] <= new_metric_calc[s];
                        out_metrics_reg[s*METRIC_W +: METRIC_W]  <= new_metric_calc[s];
                    end
                end

                if (in_fire_bank[2]) begin
                    for (s = 2*STATES_PER_BANK; s < 3*STATES_PER_BANK; s = s + 1) begin
                        metric_state_reg[s*METRIC_W +: METRIC_W] <= new_metric_calc[s];
                        out_metrics_reg[s*METRIC_W +: METRIC_W]  <= new_metric_calc[s];
                    end
                end

                if (in_fire_bank[3]) begin
                    for (s = 3*STATES_PER_BANK; s < STATE_COUNT; s = s + 1) begin
                        metric_state_reg[s*METRIC_W +: METRIC_W] <= new_metric_calc[s];
                        out_metrics_reg[s*METRIC_W +: METRIC_W]  <= new_metric_calc[s];
                    end
                end

                if (in_fire) begin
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

                if (out_fire && (retired_output_count_reg == (STEP_COUNT-1))) begin
                    job_active_reg <= 1'b0;
                end
            end
        end
    end

endmodule
