module dotp64_pipeline_core #(
    parameter int LANES       = 64,
    parameter int LANE_W      = 16,
    parameter int TAG_W       = 16,
    parameter int SUM_W       = 48,
    parameter int PIPE_STAGES = 8
) (
    input  logic                          clk,
    input  logic                          rst,
    input  logic                          s_valid,
    output logic                          s_ready,
    input  logic [LANES*LANE_W-1:0]       s_a_flat,
    input  logic [LANES*LANE_W-1:0]       s_b_flat,
    input  logic [TAG_W-1:0]              s_tag,
    output logic                          m_valid,
    input  logic                          m_ready,
    output logic signed [SUM_W-1:0]       m_sum,
    output logic [TAG_W-1:0]              m_tag
);

    localparam int PROD_W = 2*LANE_W;     // 32 for 16x16
    localparam int L2_W   = PROD_W + 1;   // 33
    localparam int L3_W   = L2_W + 1;     // 34
    localparam int L4_W   = L3_W + 1;     // 35
    localparam int L5_W   = L4_W + 1;     // 36
    localparam int L6_W   = L5_W + 1;     // 37
    localparam int L7_W   = L6_W + 1;     // 38

    generate
        if (PIPE_STAGES >= 8) begin : g_tree
            localparam int EXTRA_STAGES = PIPE_STAGES - 8;

            logic                           val_stage [0:7];
            logic [TAG_W-1:0]               tag_stage [0:7];

            logic [LANES*LANE_W-1:0]        a_s0;
            logic [LANES*LANE_W-1:0]        b_s0;

            logic signed [PROD_W-1:0]       prod_s1  [0:LANES-1];
            logic signed [L2_W-1:0]         sum32_s2 [0:(LANES/2)-1];
            logic signed [L3_W-1:0]         sum16_s3 [0:(LANES/4)-1];
            logic signed [L4_W-1:0]         sum8_s4  [0:(LANES/8)-1];
            logic signed [L5_W-1:0]         sum4_s5  [0:(LANES/16)-1];
            logic signed [L6_W-1:0]         sum2_s6  [0:(LANES/32)-1];
            logic signed [SUM_W-1:0]        sum_s7;

            logic signed [L7_W-1:0]         s7_reduce_comb;
            logic                           stall_tree;

            assign s7_reduce_comb =
                $signed({sum2_s6[0][L6_W-1], sum2_s6[0]}) +
                $signed({sum2_s6[1][L6_W-1], sum2_s6[1]});

            if (EXTRA_STAGES == 0) begin : g_noextra
                assign stall_tree = val_stage[7] && !m_ready;
                assign s_ready    = !rst && !stall_tree;
                assign m_valid    = (!rst) && val_stage[7];
                assign m_sum      = sum_s7;
                assign m_tag      = tag_stage[7];

                always_ff @(posedge clk) begin
                    int i;
                    if (rst) begin
                        for (i = 0; i < 8; i = i + 1) begin
                            val_stage[i] <= 1'b0;
                        end
                    end else if (!stall_tree) begin
                        val_stage[0] <= s_valid;
                        if (s_valid) begin
                            a_s0         <= s_a_flat;
                            b_s0         <= s_b_flat;
                            tag_stage[0] <= s_tag;
                        end

                        val_stage[1] <= val_stage[0];
                        if (val_stage[0]) begin
                            for (i = 0; i < LANES; i = i + 1) begin
                                prod_s1[i] <=
                                    $signed(a_s0[i*LANE_W +: LANE_W]) *
                                    $signed(b_s0[i*LANE_W +: LANE_W]);
                            end
                            tag_stage[1] <= tag_stage[0];
                        end

                        val_stage[2] <= val_stage[1];
                        if (val_stage[1]) begin
                            for (i = 0; i < LANES/2; i = i + 1) begin
                                sum32_s2[i] <=
                                    $signed({prod_s1[2*i][PROD_W-1], prod_s1[2*i]}) +
                                    $signed({prod_s1[2*i+1][PROD_W-1], prod_s1[2*i+1]});
                            end
                            tag_stage[2] <= tag_stage[1];
                        end

                        val_stage[3] <= val_stage[2];
                        if (val_stage[2]) begin
                            for (i = 0; i < LANES/4; i = i + 1) begin
                                sum16_s3[i] <=
                                    $signed({sum32_s2[2*i][L2_W-1], sum32_s2[2*i]}) +
                                    $signed({sum32_s2[2*i+1][L2_W-1], sum32_s2[2*i+1]});
                            end
                            tag_stage[3] <= tag_stage[2];
                        end

                        val_stage[4] <= val_stage[3];
                        if (val_stage[3]) begin
                            for (i = 0; i < LANES/8; i = i + 1) begin
                                sum8_s4[i] <=
                                    $signed({sum16_s3[2*i][L3_W-1], sum16_s3[2*i]}) +
                                    $signed({sum16_s3[2*i+1][L3_W-1], sum16_s3[2*i+1]});
                            end
                            tag_stage[4] <= tag_stage[3];
                        end

                        val_stage[5] <= val_stage[4];
                        if (val_stage[4]) begin
                            for (i = 0; i < LANES/16; i = i + 1) begin
                                sum4_s5[i] <=
                                    $signed({sum8_s4[2*i][L4_W-1], sum8_s4[2*i]}) +
                                    $signed({sum8_s4[2*i+1][L4_W-1], sum8_s4[2*i+1]});
                            end
                            tag_stage[5] <= tag_stage[4];
                        end

                        val_stage[6] <= val_stage[5];
                        if (val_stage[5]) begin
                            for (i = 0; i < LANES/32; i = i + 1) begin
                                sum2_s6[i] <=
                                    $signed({sum4_s5[2*i][L5_W-1], sum4_s5[2*i]}) +
                                    $signed({sum4_s5[2*i+1][L5_W-1], sum4_s5[2*i+1]});
                            end
                            tag_stage[6] <= tag_stage[5];
                        end

                        val_stage[7] <= val_stage[6];
                        if (val_stage[6]) begin
                            sum_s7       <= $signed({{(SUM_W-L7_W){s7_reduce_comb[L7_W-1]}}, s7_reduce_comb});
                            tag_stage[7] <= tag_stage[6];
                        end
                    end
                end
            end else begin : g_extra
                logic                    ext_val [0:EXTRA_STAGES-1];
                logic [TAG_W-1:0]        ext_tag [0:EXTRA_STAGES-1];
                logic signed [SUM_W-1:0] ext_sum [0:EXTRA_STAGES-1];

                assign stall_tree = ext_val[EXTRA_STAGES-1] && !m_ready;
                assign s_ready    = !rst && !stall_tree;
                assign m_valid    = (!rst) && ext_val[EXTRA_STAGES-1];
                assign m_sum      = ext_sum[EXTRA_STAGES-1];
                assign m_tag      = ext_tag[EXTRA_STAGES-1];

                always_ff @(posedge clk) begin
                    int i;
                    if (rst) begin
                        for (i = 0; i < 8; i = i + 1) begin
                            val_stage[i] <= 1'b0;
                        end
                        for (i = 0; i < EXTRA_STAGES; i = i + 1) begin
                            ext_val[i] <= 1'b0;
                        end
                    end else if (!stall_tree) begin
                        val_stage[0] <= s_valid;
                        if (s_valid) begin
                            a_s0         <= s_a_flat;
                            b_s0         <= s_b_flat;
                            tag_stage[0] <= s_tag;
                        end

                        val_stage[1] <= val_stage[0];
                        if (val_stage[0]) begin
                            for (i = 0; i < LANES; i = i + 1) begin
                                prod_s1[i] <=
                                    $signed(a_s0[i*LANE_W +: LANE_W]) *
                                    $signed(b_s0[i*LANE_W +: LANE_W]);
                            end
                            tag_stage[1] <= tag_stage[0];
                        end

                        val_stage[2] <= val_stage[1];
                        if (val_stage[1]) begin
                            for (i = 0; i < LANES/2; i = i + 1) begin
                                sum32_s2[i] <=
                                    $signed({prod_s1[2*i][PROD_W-1], prod_s1[2*i]}) +
                                    $signed({prod_s1[2*i+1][PROD_W-1], prod_s1[2*i+1]});
                            end
                            tag_stage[2] <= tag_stage[1];
                        end

                        val_stage[3] <= val_stage[2];
                        if (val_stage[2]) begin
                            for (i = 0; i < LANES/4; i = i + 1) begin
                                sum16_s3[i] <=
                                    $signed({sum32_s2[2*i][L2_W-1], sum32_s2[2*i]}) +
                                    $signed({sum32_s2[2*i+1][L2_W-1], sum32_s2[2*i+1]});
                            end
                            tag_stage[3] <= tag_stage[2];
                        end

                        val_stage[4] <= val_stage[3];
                        if (val_stage[3]) begin
                            for (i = 0; i < LANES/8; i = i + 1) begin
                                sum8_s4[i] <=
                                    $signed({sum16_s3[2*i][L3_W-1], sum16_s3[2*i]}) +
                                    $signed({sum16_s3[2*i+1][L3_W-1], sum16_s3[2*i+1]});
                            end
                            tag_stage[4] <= tag_stage[3];
                        end

                        val_stage[5] <= val_stage[4];
                        if (val_stage[4]) begin
                            for (i = 0; i < LANES/16; i = i + 1) begin
                                sum4_s5[i] <=
                                    $signed({sum8_s4[2*i][L4_W-1], sum8_s4[2*i]}) +
                                    $signed({sum8_s4[2*i+1][L4_W-1], sum8_s4[2*i+1]});
                            end
                            tag_stage[5] <= tag_stage[4];
                        end

                        val_stage[6] <= val_stage[5];
                        if (val_stage[5]) begin
                            for (i = 0; i < LANES/32; i = i + 1) begin
                                sum2_s6[i] <=
                                    $signed({sum4_s5[2*i][L5_W-1], sum4_s5[2*i]}) +
                                    $signed({sum4_s5[2*i+1][L5_W-1], sum4_s5[2*i+1]});
                            end
                            tag_stage[6] <= tag_stage[5];
                        end

                        val_stage[7] <= val_stage[6];
                        if (val_stage[6]) begin
                            sum_s7       <= $signed({{(SUM_W-L7_W){s7_reduce_comb[L7_W-1]}}, s7_reduce_comb});
                            tag_stage[7] <= tag_stage[6];
                        end

                        ext_val[0] <= val_stage[7];
                        if (val_stage[7]) begin
                            ext_sum[0] <= sum_s7;
                            ext_tag[0] <= tag_stage[7];
                        end

                        for (i = 1; i < EXTRA_STAGES; i = i + 1) begin
                            ext_val[i] <= ext_val[i-1];
                            if (ext_val[i-1]) begin
                                ext_sum[i] <= ext_sum[i-1];
                                ext_tag[i] <= ext_tag[i-1];
                            end
                        end
                    end
                end
            end
        end else begin : g_fallback_short_pipeline
            logic signed [SUM_W-1:0] sum_pipe [0:PIPE_STAGES-1];
            logic [TAG_W-1:0]        tag_pipe [0:PIPE_STAGES-1];
            logic                    val_pipe [0:PIPE_STAGES-1];
            logic                    stall_fb;

            function automatic logic signed [SUM_W-1:0] dotp_exact(
                input logic [LANES*LANE_W-1:0] a_vec,
                input logic [LANES*LANE_W-1:0] b_vec
            );
                logic signed [SUM_W-1:0] acc;
                logic signed [LANE_W-1:0] a_lane;
                logic signed [LANE_W-1:0] b_lane;
                logic signed [PROD_W-1:0] prod;
                int j;
                begin
                    acc = '0;
                    for (j = 0; j < LANES; j = j + 1) begin
                        a_lane = $signed(a_vec[j*LANE_W +: LANE_W]);
                        b_lane = $signed(b_vec[j*LANE_W +: LANE_W]);
                        prod   = a_lane * b_lane;
                        acc    = acc + $signed({{(SUM_W-PROD_W){prod[PROD_W-1]}}, prod});
                    end
                    dotp_exact = acc;
                end
            endfunction

            assign stall_fb = val_pipe[PIPE_STAGES-1] && !m_ready;
            assign s_ready  = !rst && !stall_fb;
            assign m_valid  = (!rst) && val_pipe[PIPE_STAGES-1];
            assign m_sum    = sum_pipe[PIPE_STAGES-1];
            assign m_tag    = tag_pipe[PIPE_STAGES-1];

            always_ff @(posedge clk) begin
                int i;
                if (rst) begin
                    for (i = 0; i < PIPE_STAGES; i = i + 1) begin
                        val_pipe[i] <= 1'b0;
                    end
                end else if (!stall_fb) begin
                    val_pipe[0] <= s_valid;
                    if (s_valid) begin
                        sum_pipe[0] <= dotp_exact(s_a_flat, s_b_flat);
                        tag_pipe[0] <= s_tag;
                    end

                    for (i = 1; i < PIPE_STAGES; i = i + 1) begin
                        val_pipe[i] <= val_pipe[i-1];
                        if (val_pipe[i-1]) begin
                            sum_pipe[i] <= sum_pipe[i-1];
                            tag_pipe[i] <= tag_pipe[i-1];
                        end
                    end
                end
            end
        end
    endgenerate

endmodule
