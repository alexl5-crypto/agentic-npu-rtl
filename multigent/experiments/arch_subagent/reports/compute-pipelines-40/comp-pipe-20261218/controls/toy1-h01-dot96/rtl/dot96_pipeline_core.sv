module dot96_pipeline_core #(
    parameter int FEATURE_COUNT = 96,
    parameter int LANE_WIDTH    = 16,
    parameter int TAG_WIDTH     = 16,
    parameter int SUM_WIDTH     = 48,
    parameter int PIPE_STAGES   = 8
) (
    input  logic                                 clk,
    input  logic                                 rst,
    input  logic                                 s_valid,
    output logic                                 s_ready,
    input  logic [FEATURE_COUNT*LANE_WIDTH-1:0] s_a_flat,
    input  logic [FEATURE_COUNT*LANE_WIDTH-1:0] s_b_flat,
    input  logic [TAG_WIDTH-1:0]                s_tag,
    output logic                                 m_valid,
    input  logic                                 m_ready,
    output logic signed [SUM_WIDTH-1:0]         m_sum,
    output logic [TAG_WIDTH-1:0]                m_tag
);

    localparam int N0 = FEATURE_COUNT;   // 96
    localparam int N1 = (N0 + 1) / 2;    // 48
    localparam int N2 = (N1 + 1) / 2;    // 24
    localparam int N3 = (N2 + 1) / 2;    // 12
    localparam int N4 = (N3 + 1) / 2;    // 6
    localparam int N5 = (N4 + 1) / 2;    // 3
    localparam int N6 = (N5 + 1) / 2;    // 2
    localparam int N7 = (N6 + 1) / 2;    // 1

    localparam int EXTRA_STAGES = (PIPE_STAGES > 8) ? (PIPE_STAGES - 8) : 0;
    localparam int EXTRA_ARR    = (EXTRA_STAGES > 0) ? EXTRA_STAGES : 1;

    logic signed [LANE_WIDTH-1:0] lane_a [0:N0-1];
    logic signed [LANE_WIDTH-1:0] lane_b [0:N0-1];

    logic signed [SUM_WIDTH-1:0] sum_s0 [0:N0-1];
    logic signed [SUM_WIDTH-1:0] sum_s1 [0:N1-1];
    logic signed [SUM_WIDTH-1:0] sum_s2 [0:N2-1];
    logic signed [SUM_WIDTH-1:0] sum_s3 [0:N3-1];
    logic signed [SUM_WIDTH-1:0] sum_s4 [0:N4-1];
    logic signed [SUM_WIDTH-1:0] sum_s5 [0:N5-1];
    logic signed [SUM_WIDTH-1:0] sum_s6 [0:N6-1];
    logic signed [SUM_WIDTH-1:0] sum_s7;

    logic [TAG_WIDTH-1:0] tag_s0, tag_s1, tag_s2, tag_s3, tag_s4, tag_s5, tag_s6, tag_s7;
    logic                 v_s0,   v_s1,   v_s2,   v_s3,   v_s4,   v_s5,   v_s6,   v_s7;

    logic signed [SUM_WIDTH-1:0] extra_sum   [0:EXTRA_ARR-1];
    logic [TAG_WIDTH-1:0]        extra_tag   [0:EXTRA_ARR-1];
    logic                        extra_valid [0:EXTRA_ARR-1];

    logic signed [SUM_WIDTH-1:0] hold_sum;
    logic [TAG_WIDTH-1:0]        hold_tag;
    logic                        hold_valid;

    logic                        can_advance;
    logic                        accept_fire;

    logic signed [SUM_WIDTH-1:0] src_sum;
    logic [TAG_WIDTH-1:0]        src_tag;
    logic                        src_valid;

    integer i;
    integer j;
    logic signed [SUM_WIDTH-1:0] acc;

    always_comb begin
        for (i = 0; i < N0; i = i + 1) begin
            lane_a[i] = $signed(s_a_flat[i*LANE_WIDTH +: LANE_WIDTH]);
            lane_b[i] = $signed(s_b_flat[i*LANE_WIDTH +: LANE_WIDTH]);
        end
    end

    assign m_valid = hold_valid;
    assign m_sum   = hold_sum;
    assign m_tag   = hold_tag;

    assign can_advance = (~hold_valid) | m_ready;
    assign s_ready     = (~rst) & can_advance;
    assign accept_fire = s_valid & s_ready;

    always_comb begin
        src_valid = 1'b0;
        src_tag   = '0;
        src_sum   = '0;

        if (PIPE_STAGES <= 8) begin
            case (PIPE_STAGES)
                1: begin
                    src_valid = v_s0;
                    src_tag   = tag_s0;
                    acc = '0;
                    for (i = 0; i < N0; i = i + 1) acc = acc + sum_s0[i];
                    src_sum = acc;
                end
                2: begin
                    src_valid = v_s1;
                    src_tag   = tag_s1;
                    acc = '0;
                    for (i = 0; i < N1; i = i + 1) acc = acc + sum_s1[i];
                    src_sum = acc;
                end
                3: begin
                    src_valid = v_s2;
                    src_tag   = tag_s2;
                    acc = '0;
                    for (i = 0; i < N2; i = i + 1) acc = acc + sum_s2[i];
                    src_sum = acc;
                end
                4: begin
                    src_valid = v_s3;
                    src_tag   = tag_s3;
                    acc = '0;
                    for (i = 0; i < N3; i = i + 1) acc = acc + sum_s3[i];
                    src_sum = acc;
                end
                5: begin
                    src_valid = v_s4;
                    src_tag   = tag_s4;
                    acc = '0;
                    for (i = 0; i < N4; i = i + 1) acc = acc + sum_s4[i];
                    src_sum = acc;
                end
                6: begin
                    src_valid = v_s5;
                    src_tag   = tag_s5;
                    acc = '0;
                    for (i = 0; i < N5; i = i + 1) acc = acc + sum_s5[i];
                    src_sum = acc;
                end
                7: begin
                    src_valid = v_s6;
                    src_tag   = tag_s6;
                    src_sum   = sum_s6[0] + sum_s6[1];
                end
                default: begin
                    src_valid = v_s7;
                    src_tag   = tag_s7;
                    src_sum   = sum_s7;
                end
            endcase
        end else begin
            src_valid = extra_valid[EXTRA_STAGES-1];
            src_tag   = extra_tag[EXTRA_STAGES-1];
            src_sum   = extra_sum[EXTRA_STAGES-1];
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            v_s0 <= 1'b0;
            v_s1 <= 1'b0;
            v_s2 <= 1'b0;
            v_s3 <= 1'b0;
            v_s4 <= 1'b0;
            v_s5 <= 1'b0;
            v_s6 <= 1'b0;
            v_s7 <= 1'b0;

            hold_valid <= 1'b0;
            hold_sum   <= '0;
            hold_tag   <= '0;

            tag_s0 <= '0;
            tag_s1 <= '0;
            tag_s2 <= '0;
            tag_s3 <= '0;
            tag_s4 <= '0;
            tag_s5 <= '0;
            tag_s6 <= '0;
            tag_s7 <= '0;

            for (i = 0; i < EXTRA_ARR; i = i + 1) begin
                extra_valid[i] <= 1'b0;
                extra_sum[i]   <= '0;
                extra_tag[i]   <= '0;
            end
        end else if (can_advance) begin
            v_s7 <= v_s6;
            v_s6 <= v_s5;
            v_s5 <= v_s4;
            v_s4 <= v_s3;
            v_s3 <= v_s2;
            v_s2 <= v_s1;
            v_s1 <= v_s0;
            v_s0 <= accept_fire;

            tag_s7 <= tag_s6;
            tag_s6 <= tag_s5;
            tag_s5 <= tag_s4;
            tag_s4 <= tag_s3;
            tag_s3 <= tag_s2;
            tag_s2 <= tag_s1;
            tag_s1 <= tag_s0;
            tag_s0 <= s_tag;

            for (i = 0; i < N1; i = i + 1) begin
                sum_s1[i] <= sum_s0[2*i] + sum_s0[2*i+1];
            end
            for (i = 0; i < N2; i = i + 1) begin
                sum_s2[i] <= sum_s1[2*i] + sum_s1[2*i+1];
            end
            for (i = 0; i < N3; i = i + 1) begin
                sum_s3[i] <= sum_s2[2*i] + sum_s2[2*i+1];
            end
            for (i = 0; i < N4; i = i + 1) begin
                sum_s4[i] <= sum_s3[2*i] + sum_s3[2*i+1];
            end
            for (i = 0; i < N5; i = i + 1) begin
                sum_s5[i] <= sum_s4[2*i] + sum_s4[2*i+1];
            end

            sum_s6[0] <= sum_s5[0] + sum_s5[1];
            sum_s6[1] <= sum_s5[2];
            sum_s7    <= sum_s6[0] + sum_s6[1];

            for (i = 0; i < N0; i = i + 1) begin
                logic signed [(2*LANE_WIDTH)-1:0] prod;
                prod = lane_a[i] * lane_b[i];
                sum_s0[i] <= prod;
            end

            if (EXTRA_STAGES > 0) begin
                extra_valid[0] <= v_s7;
                extra_tag[0]   <= tag_s7;
                extra_sum[0]   <= sum_s7;
                for (j = 1; j < EXTRA_STAGES; j = j + 1) begin
                    extra_valid[j] <= extra_valid[j-1];
                    extra_tag[j]   <= extra_tag[j-1];
                    extra_sum[j]   <= extra_sum[j-1];
                end
            end

            hold_valid <= src_valid;
            hold_tag   <= src_tag;
            hold_sum   <= src_sum;
        end
    end

endmodule
