module mult128_signed16 #(
    parameter int LANES  = 128,
    parameter int IN_W   = 16,
    parameter int PROD_W = 32
) (
    input  logic [LANES*IN_W-1:0]   a_flat,
    input  logic [LANES*IN_W-1:0]   b_flat,
    output logic [LANES*PROD_W-1:0] prod_flat
);

    genvar i;
    generate
        for (i = 0; i < LANES; i++) begin : g_lane_mul
            wire signed [IN_W-1:0] a_lane;
            wire signed [IN_W-1:0] b_lane;
            wire signed [PROD_W-1:0] p_lane;

            assign a_lane = a_flat[IN_W*i +: IN_W];
            assign b_lane = b_flat[IN_W*i +: IN_W];
            assign p_lane = a_lane * b_lane;
            assign prod_flat[PROD_W*i +: PROD_W] = p_lane;
        end
    endgenerate

endmodule
