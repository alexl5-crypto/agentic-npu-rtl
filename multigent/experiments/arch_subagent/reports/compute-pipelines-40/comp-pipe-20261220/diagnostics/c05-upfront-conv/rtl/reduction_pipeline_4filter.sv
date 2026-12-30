module reduction_pipeline_4filter #(
    parameter int FILTER_COUNT         = 4,
    parameter int LANE_COUNT           = 112,
    parameter int REDUCTION_LEAF_COUNT = 128
) (
    input  logic          clk,
    input  logic          rst,
    input  logic          s1_valid,
    input  logic [14335:0] s1_products,
    input  logic [15:0]   s1_tag,
    output logic          out_valid,
    output logic [191:0]  out_sums,
    output logic [15:0]   out_tag
);

    localparam int N2 = REDUCTION_LEAF_COUNT / 2;
    localparam int N3 = REDUCTION_LEAF_COUNT / 4;
    localparam int N4 = REDUCTION_LEAF_COUNT / 8;
    localparam int N5 = REDUCTION_LEAF_COUNT / 16;
    localparam int N6 = REDUCTION_LEAF_COUNT / 32;
    localparam int N7 = REDUCTION_LEAF_COUNT / 64;

    logic signed [31:0] s1_leaf [0:FILTER_COUNT-1][0:REDUCTION_LEAF_COUNT-1];

    logic signed [32:0] s2_nodes [0:FILTER_COUNT-1][0:N2-1];
    logic signed [33:0] s3_nodes [0:FILTER_COUNT-1][0:N3-1];
    logic signed [34:0] s4_nodes [0:FILTER_COUNT-1][0:N4-1];
    logic signed [35:0] s5_nodes [0:FILTER_COUNT-1][0:N5-1];
    logic signed [36:0] s6_nodes [0:FILTER_COUNT-1][0:N6-1];
    logic signed [37:0] s7_nodes [0:FILTER_COUNT-1][0:N7-1];

    logic signed [38:0] s8_root_comb [0:FILTER_COUNT-1];

    logic        s2_valid, s3_valid, s4_valid, s5_valid, s6_valid, s7_valid;
    logic [15:0] s2_tag, s3_tag, s4_tag, s5_tag, s6_tag, s7_tag;

    always_comb begin
        for (int h = 0; h < FILTER_COUNT; h++) begin
            for (int i = 0; i < REDUCTION_LEAF_COUNT; i++) begin
                if (i < LANE_COUNT) begin
                    s1_leaf[h][i] = $signed(s1_products[(((h*LANE_COUNT)+i)*32) +: 32]);
                end else begin
                    s1_leaf[h][i] = '0;
                end
            end
        end
    end

    always_comb begin
        for (int h = 0; h < FILTER_COUNT; h++) begin
            s8_root_comb[h] =
                $signed({s7_nodes[h][0][37], s7_nodes[h][0]}) +
                $signed({s7_nodes[h][1][37], s7_nodes[h][1]});
        end
    end

    always_ff @(posedge clk) begin
        s2_tag <= s1_tag;
        s3_tag <= s2_tag;
        s4_tag <= s3_tag;
        s5_tag <= s4_tag;
        s6_tag <= s5_tag;
        s7_tag <= s6_tag;
        out_tag <= s7_tag;

        for (int h = 0; h < FILTER_COUNT; h++) begin
            for (int n = 0; n < N2; n++) begin
                s2_nodes[h][n] <=
                    $signed({s1_leaf[h][2*n][31],   s1_leaf[h][2*n]}) +
                    $signed({s1_leaf[h][2*n+1][31], s1_leaf[h][2*n+1]});
            end

            for (int n = 0; n < N3; n++) begin
                s3_nodes[h][n] <=
                    $signed({s2_nodes[h][2*n][32],   s2_nodes[h][2*n]}) +
                    $signed({s2_nodes[h][2*n+1][32], s2_nodes[h][2*n+1]});
            end

            for (int n = 0; n < N4; n++) begin
                s4_nodes[h][n] <=
                    $signed({s3_nodes[h][2*n][33],   s3_nodes[h][2*n]}) +
                    $signed({s3_nodes[h][2*n+1][33], s3_nodes[h][2*n+1]});
            end

            for (int n = 0; n < N5; n++) begin
                s5_nodes[h][n] <=
                    $signed({s4_nodes[h][2*n][34],   s4_nodes[h][2*n]}) +
                    $signed({s4_nodes[h][2*n+1][34], s4_nodes[h][2*n+1]});
            end

            for (int n = 0; n < N6; n++) begin
                s6_nodes[h][n] <=
                    $signed({s5_nodes[h][2*n][35],   s5_nodes[h][2*n]}) +
                    $signed({s5_nodes[h][2*n+1][35], s5_nodes[h][2*n+1]});
            end

            for (int n = 0; n < N7; n++) begin
                s7_nodes[h][n] <=
                    $signed({s6_nodes[h][2*n][36],   s6_nodes[h][2*n]}) +
                    $signed({s6_nodes[h][2*n+1][36], s6_nodes[h][2*n+1]});
            end

            out_sums[(h*48) +: 48] <= {{9{s8_root_comb[h][38]}}, s8_root_comb[h]};
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            s2_valid  <= 1'b0;
            s3_valid  <= 1'b0;
            s4_valid  <= 1'b0;
            s5_valid  <= 1'b0;
            s6_valid  <= 1'b0;
            s7_valid  <= 1'b0;
            out_valid <= 1'b0;
        end else begin
            s2_valid  <= s1_valid;
            s3_valid  <= s2_valid;
            s4_valid  <= s3_valid;
            s5_valid  <= s4_valid;
            s6_valid  <= s5_valid;
            s7_valid  <= s6_valid;
            out_valid <= s7_valid;
        end
    end

endmodule
