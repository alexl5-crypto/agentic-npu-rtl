module dotp64_elastic_core #(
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
    input  logic [LANE_COUNT*LANE_WIDTH-1:0]   a_flat,
    input  logic [LANE_COUNT*LANE_WIDTH-1:0]   b_flat,
    input  logic [TAG_WIDTH-1:0]               in_tag,
    output logic                                out_valid,
    input  logic                                out_ready,
    output logic signed [SUM_WIDTH-1:0]        out_sum,
    output logic [TAG_WIDTH-1:0]               out_tag
);

    localparam int PROD_WIDTH = 2 * LANE_WIDTH;

    // S0 capture
    logic [LANE_COUNT*LANE_WIDTH-1:0] s0_a;
    logic [LANE_COUNT*LANE_WIDTH-1:0] s0_b;
    logic [TAG_WIDTH-1:0]             tag0;

    // S1 products (stored sign-extended to SUM_WIDTH)
    logic signed [SUM_WIDTH-1:0] s1_prod [0:LANE_COUNT-1];
    logic [TAG_WIDTH-1:0]        tag1;

    // Reduction stages
    logic signed [SUM_WIDTH-1:0] s2_sum [0:31];
    logic [TAG_WIDTH-1:0]        tag2;

    logic signed [SUM_WIDTH-1:0] s3_sum [0:15];
    logic [TAG_WIDTH-1:0]        tag3;

    logic signed [SUM_WIDTH-1:0] s4_sum [0:7];
    logic [TAG_WIDTH-1:0]        tag4;

    logic signed [SUM_WIDTH-1:0] s5_sum [0:3];
    logic [TAG_WIDTH-1:0]        tag5;

    logic signed [SUM_WIDTH-1:0] s6_sum [0:1];
    logic [TAG_WIDTH-1:0]        tag6;

    logic signed [SUM_WIDTH-1:0] s7_sum;
    logic [TAG_WIDTH-1:0]        tag7;

    // S8 output hold
    logic signed [SUM_WIDTH-1:0] s8_sum;
    logic [TAG_WIDTH-1:0]        tag8;

    // Valid bits S0..S8
    logic valid0, valid1, valid2, valid3, valid4, valid5, valid6, valid7, valid8;

    // Ready chain S8..S0
    logic ready8, ready7, ready6, ready5, ready4, ready3, ready2, ready1, ready0;

    // Localized replicated control nets
    logic        s8_shift_en, s8_data_en;
    logic        s7_shift_en, s7_data_en_sum, s7_data_en_tag;
    logic [7:0]  s2_shift_en_cluster;
    logic [7:0]  s2_data_en_cluster;

    integer i;
    integer c;

    always_comb begin
        ready8 = (~valid8) | out_ready;
        ready7 = (~valid7) | ready8;
        ready6 = (~valid6) | ready7;
        ready5 = (~valid5) | ready6;
        ready4 = (~valid4) | ready5;
        ready3 = (~valid3) | ready4;
        ready2 = (~valid2) | ready3;
        ready1 = (~valid1) | ready2;
        ready0 = (~valid0) | ready1;

        // Replicated/localized enables
        s8_shift_en    = ready8;
        s8_data_en     = ready8 & valid7;

        s7_shift_en    = ready7;
        s7_data_en_sum = ready7 & valid6;
        s7_data_en_tag = ready7 & valid6;

        for (c = 0; c < 8; c = c + 1) begin
            s2_shift_en_cluster[c] = ready2;
            s2_data_en_cluster[c]  = ready2 & valid1;
        end
    end

    assign in_ready  = ready0 & (~rst);
    assign out_valid = valid8 & (~rst);
    assign out_sum   = s8_sum;
    assign out_tag   = tag8;

    always_ff @(posedge clk) begin
        if (rst) begin
            valid0 <= 1'b0;
            valid1 <= 1'b0;
            valid2 <= 1'b0;
            valid3 <= 1'b0;
            valid4 <= 1'b0;
            valid5 <= 1'b0;
            valid6 <= 1'b0;
            valid7 <= 1'b0;
            valid8 <= 1'b0;

            s0_a <= '0;
            s0_b <= '0;
            tag0 <= '0;

            for (i = 0; i < LANE_COUNT; i = i + 1) begin
                s1_prod[i] <= '0;
            end
            tag1 <= '0;

            for (i = 0; i < 32; i = i + 1) s2_sum[i] <= '0;
            tag2 <= '0;

            for (i = 0; i < 16; i = i + 1) s3_sum[i] <= '0;
            tag3 <= '0;

            for (i = 0; i < 8; i = i + 1) s4_sum[i] <= '0;
            tag4 <= '0;

            for (i = 0; i < 4; i = i + 1) s5_sum[i] <= '0;
            tag5 <= '0;

            for (i = 0; i < 2; i = i + 1) s6_sum[i] <= '0;
            tag6 <= '0;

            s7_sum <= '0;
            tag7 <= '0;

            s8_sum <= '0;
            tag8 <= '0;
        end else begin
            // S8 output hold register
            if (s8_shift_en) begin
                valid8 <= valid7;
            end
            if (s8_data_en) begin
                s8_sum <= s7_sum;
                tag8 <= tag7;
            end

            // S7 reduce 2->1
            if (s7_shift_en) begin
                valid7 <= valid6;
            end
            if (s7_data_en_sum) begin
                s7_sum <= s6_sum[0] + s6_sum[1];
            end
            if (s7_data_en_tag) begin
                tag7 <= tag6;
            end

            // S6 reduce 4->2
            if (ready6) begin
                valid6 <= valid5;
                if (valid5) begin
                    s6_sum[0] <= s5_sum[0] + s5_sum[1];
                    s6_sum[1] <= s5_sum[2] + s5_sum[3];
                    tag6 <= tag5;
                end
            end

            // S5 reduce 8->4
            if (ready5) begin
                valid5 <= valid4;
                if (valid4) begin
                    for (i = 0; i < 4; i = i + 1) begin
                        s5_sum[i] <= s4_sum[2*i] + s4_sum[2*i+1];
                    end
                    tag5 <= tag4;
                end
            end

            // S4 reduce 16->8
            if (ready4) begin
                valid4 <= valid3;
                if (valid3) begin
                    for (i = 0; i < 8; i = i + 1) begin
                        s4_sum[i] <= s3_sum[2*i] + s3_sum[2*i+1];
                    end
                    tag4 <= tag3;
                end
            end

            // S3 reduce 32->16
            if (ready3) begin
                valid3 <= valid2;
                if (valid2) begin
                    for (i = 0; i < 16; i = i + 1) begin
                        s3_sum[i] <= s2_sum[2*i] + s2_sum[2*i+1];
                    end
                    tag3 <= tag2;
                end
            end

            // S2 reduce 64->32 (clustered enable fanout)
            if (s2_shift_en_cluster[0]) begin
                valid2 <= valid1;
            end
            if (s2_data_en_cluster[0]) begin
                s2_sum[0] <= s1_prod[0] + s1_prod[1];
                s2_sum[1] <= s1_prod[2] + s1_prod[3];
                s2_sum[2] <= s1_prod[4] + s1_prod[5];
                s2_sum[3] <= s1_prod[6] + s1_prod[7];
                tag2 <= tag1;
            end
            if (s2_data_en_cluster[1]) begin
                s2_sum[4] <= s1_prod[8] + s1_prod[9];
                s2_sum[5] <= s1_prod[10] + s1_prod[11];
                s2_sum[6] <= s1_prod[12] + s1_prod[13];
                s2_sum[7] <= s1_prod[14] + s1_prod[15];
            end
            if (s2_data_en_cluster[2]) begin
                s2_sum[8] <= s1_prod[16] + s1_prod[17];
                s2_sum[9] <= s1_prod[18] + s1_prod[19];
                s2_sum[10] <= s1_prod[20] + s1_prod[21];
                s2_sum[11] <= s1_prod[22] + s1_prod[23];
            end
            if (s2_data_en_cluster[3]) begin
                s2_sum[12] <= s1_prod[24] + s1_prod[25];
                s2_sum[13] <= s1_prod[26] + s1_prod[27];
                s2_sum[14] <= s1_prod[28] + s1_prod[29];
                s2_sum[15] <= s1_prod[30] + s1_prod[31];
            end
            if (s2_data_en_cluster[4]) begin
                s2_sum[16] <= s1_prod[32] + s1_prod[33];
                s2_sum[17] <= s1_prod[34] + s1_prod[35];
                s2_sum[18] <= s1_prod[36] + s1_prod[37];
                s2_sum[19] <= s1_prod[38] + s1_prod[39];
            end
            if (s2_data_en_cluster[5]) begin
                s2_sum[20] <= s1_prod[40] + s1_prod[41];
                s2_sum[21] <= s1_prod[42] + s1_prod[43];
                s2_sum[22] <= s1_prod[44] + s1_prod[45];
                s2_sum[23] <= s1_prod[46] + s1_prod[47];
            end
            if (s2_data_en_cluster[6]) begin
                s2_sum[24] <= s1_prod[48] + s1_prod[49];
                s2_sum[25] <= s1_prod[50] + s1_prod[51];
                s2_sum[26] <= s1_prod[52] + s1_prod[53];
                s2_sum[27] <= s1_prod[54] + s1_prod[55];
            end
            if (s2_data_en_cluster[7]) begin
                s2_sum[28] <= s1_prod[56] + s1_prod[57];
                s2_sum[29] <= s1_prod[58] + s1_prod[59];
                s2_sum[30] <= s1_prod[60] + s1_prod[61];
                s2_sum[31] <= s1_prod[62] + s1_prod[63];
            end

            // S1 multiply stage
            if (ready1) begin
                valid1 <= valid0;
                if (valid0) begin
                    for (i = 0; i < LANE_COUNT; i = i + 1) begin
                        logic signed [LANE_WIDTH-1:0] a_lane;
                        logic signed [LANE_WIDTH-1:0] b_lane;
                        logic signed [PROD_WIDTH-1:0] prod_lane;
                        a_lane = $signed(s0_a[LANE_WIDTH*i +: LANE_WIDTH]);
                        b_lane = $signed(s0_b[LANE_WIDTH*i +: LANE_WIDTH]);
                        prod_lane = a_lane * b_lane;
                        s1_prod[i] <= {{(SUM_WIDTH-PROD_WIDTH){prod_lane[PROD_WIDTH-1]}}, prod_lane};
                    end
                    tag1 <= tag0;
                end
            end

            // S0 input capture
            if (ready0) begin
                valid0 <= in_valid;
                if (in_valid) begin
                    s0_a <= a_flat;
                    s0_b <= b_flat;
                    tag0 <= in_tag;
                end
            end
        end
    end

endmodule
