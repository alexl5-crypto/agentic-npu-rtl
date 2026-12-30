module dot_head_engine96 #(
    parameter int LANES = 96,
    parameter int ELEM_WIDTH = 16,
    parameter int PRODUCT_WIDTH = 32,
    parameter int SUM_WIDTH = 48
) (
    input  logic                           clk,
    input  logic [LANES*ELEM_WIDTH-1:0]    q_head_flat,
    input  logic [LANES*ELEM_WIDTH-1:0]    k_head_flat,
    output logic signed [SUM_WIDTH-1:0]    sum_out
);

    localparam int W1 = PRODUCT_WIDTH;
    localparam int W2 = PRODUCT_WIDTH + 1;
    localparam int W3 = PRODUCT_WIDTH + 2;
    localparam int W4 = PRODUCT_WIDTH + 3;
    localparam int W5 = PRODUCT_WIDTH + 4;
    localparam int W6 = PRODUCT_WIDTH + 5;
    localparam int W7 = PRODUCT_WIDTH + 6;
    localparam int W8 = PRODUCT_WIDTH + 7;

    logic signed [W1-1:0] s1_prod [0:LANES-1];
    logic signed [W2-1:0] s2_sum  [0:(LANES/2)-1];
    logic signed [W3-1:0] s3_sum  [0:(LANES/4)-1];
    logic signed [W4-1:0] s4_sum  [0:(LANES/8)-1];
    logic signed [W5-1:0] s5_sum  [0:(LANES/16)-1];
    logic signed [W6-1:0] s6_sum  [0:(LANES/32)-1];
    logic signed [W7-1:0] s7_sum  [0:1];
    logic signed [W8-1:0] s8_sum;

    integer i;

    function automatic logic signed [PRODUCT_WIDTH-1:0] mul_elem(
        input logic [ELEM_WIDTH-1:0] a_bits,
        input logic [ELEM_WIDTH-1:0] b_bits
    );
        logic signed [ELEM_WIDTH-1:0] a_s;
        logic signed [ELEM_WIDTH-1:0] b_s;
        begin
            a_s = a_bits;
            b_s = b_bits;
            mul_elem = a_s * b_s;
        end
    endfunction

    always_ff @(posedge clk) begin
        // S1: 96 lane products
        for (i = 0; i < LANES; i = i + 1) begin
            s1_prod[i] <= mul_elem(
                q_head_flat[i*ELEM_WIDTH +: ELEM_WIDTH],
                k_head_flat[i*ELEM_WIDTH +: ELEM_WIDTH]
            );
        end

        // S2: 96 -> 48
        for (i = 0; i < LANES/2; i = i + 1) begin
            s2_sum[i] <=
                $signed({s1_prod[2*i][W1-1],   s1_prod[2*i]}) +
                $signed({s1_prod[2*i+1][W1-1], s1_prod[2*i+1]});
        end

        // S3: 48 -> 24
        for (i = 0; i < LANES/4; i = i + 1) begin
            s3_sum[i] <=
                $signed({s2_sum[2*i][W2-1],   s2_sum[2*i]}) +
                $signed({s2_sum[2*i+1][W2-1], s2_sum[2*i+1]});
        end

        // S4: 24 -> 12
        for (i = 0; i < LANES/8; i = i + 1) begin
            s4_sum[i] <=
                $signed({s3_sum[2*i][W3-1],   s3_sum[2*i]}) +
                $signed({s3_sum[2*i+1][W3-1], s3_sum[2*i+1]});
        end

        // S5: 12 -> 6
        for (i = 0; i < LANES/16; i = i + 1) begin
            s5_sum[i] <=
                $signed({s4_sum[2*i][W4-1],   s4_sum[2*i]}) +
                $signed({s4_sum[2*i+1][W4-1], s4_sum[2*i+1]});
        end

        // S6: 6 -> 3
        for (i = 0; i < LANES/32; i = i + 1) begin
            s6_sum[i] <=
                $signed({s5_sum[2*i][W5-1],   s5_sum[2*i]}) +
                $signed({s5_sum[2*i+1][W5-1], s5_sum[2*i+1]});
        end

        // S7: 3 -> 2 (odd carry path preserved)
        s7_sum[0] <=
            $signed({s6_sum[0][W6-1], s6_sum[0]}) +
            $signed({s6_sum[1][W6-1], s6_sum[1]});
        s7_sum[1] <= $signed({s6_sum[2][W6-1], s6_sum[2]});

        // S8: 2 -> 1
        s8_sum <=
            $signed({s7_sum[0][W7-1], s7_sum[0]}) +
            $signed({s7_sum[1][W7-1], s7_sum[1]});
    end

    assign sum_out = $signed({{(SUM_WIDTH-W8){s8_sum[W8-1]}}, s8_sum});

endmodule
