module head_dot80_pipeline #(
    parameter int NUM_FEATURES = 80,
    parameter int PAD_FEATURES = 128,
    parameter int LANE_W       = 16,
    parameter int PROD_W       = 32,
    parameter int ACC_W        = 39,
    parameter int OUT_W        = 48,
    parameter int PIPE_LATENCY = 8
) (
    input  logic                              clk,
    input  logic [NUM_FEATURES*LANE_W-1:0]   q_vec,
    input  logic [NUM_FEATURES*LANE_W-1:0]   k_vec,
    output logic signed [OUT_W-1:0]          sum_out
);

    localparam int PAD64 = PAD_FEATURES / 2;
    localparam int PAD32 = PAD_FEATURES / 4;
    localparam int PAD16 = PAD_FEATURES / 8;
    localparam int PAD8  = PAD_FEATURES / 16;
    localparam int PAD4  = PAD_FEATURES / 32;
    localparam int PAD2  = PAD_FEATURES / 64;

    logic signed [LANE_W-1:0] q_lane [0:NUM_FEATURES-1];
    logic signed [LANE_W-1:0] k_lane [0:NUM_FEATURES-1];

    logic signed [PROD_W-1:0] products_stage1 [0:PAD_FEATURES-1];
    logic signed [ACC_W-1:0]  partial_sums_l1 [0:PAD64-1];
    logic signed [ACC_W-1:0]  partial_sums_l2 [0:PAD32-1];
    logic signed [ACC_W-1:0]  partial_sums_l3 [0:PAD16-1];
    logic signed [ACC_W-1:0]  partial_sums_l4 [0:PAD8-1];
    logic signed [ACC_W-1:0]  partial_sums_l5 [0:PAD4-1];
    logic signed [ACC_W-1:0]  partial_sums_l6 [0:PAD2-1];
    logic signed [ACC_W-1:0]  partial_sums_l7;

    // Maximum extra stages for legal PIPE_LATENCY range 8..16.
    logic signed [ACC_W-1:0] extra_pipe [0:7];
    logic signed [ACC_W-1:0] final_acc;

    function automatic logic signed [ACC_W-1:0] sx_prod(input logic signed [PROD_W-1:0] v);
        sx_prod = {{(ACC_W-PROD_W){v[PROD_W-1]}}, v};
    endfunction

    genvar gi;
    generate
        for (gi = 0; gi < NUM_FEATURES; gi = gi + 1) begin : g_lane_unpack
            assign q_lane[gi] = $signed(q_vec[gi*LANE_W +: LANE_W]);
            assign k_lane[gi] = $signed(k_vec[gi*LANE_W +: LANE_W]);
        end
    endgenerate

    integer i;
    always_ff @(posedge clk) begin
        // Stage 1: exact signed lane products (real lanes only)
        for (i = 0; i < NUM_FEATURES; i = i + 1) begin
            products_stage1[i] <= q_lane[i] * k_lane[i];
        end
        // Zero padding leaves for balanced tree (no extra multipliers)
        for (i = NUM_FEATURES; i < PAD_FEATURES; i = i + 1) begin
            products_stage1[i] <= '0;
        end

        // Registered reduction tree levels
        for (i = 0; i < PAD64; i = i + 1) begin
            partial_sums_l1[i] <= sx_prod(products_stage1[2*i]) + sx_prod(products_stage1[2*i + 1]);
        end
        for (i = 0; i < PAD32; i = i + 1) begin
            partial_sums_l2[i] <= partial_sums_l1[2*i] + partial_sums_l1[2*i + 1];
        end
        for (i = 0; i < PAD16; i = i + 1) begin
            partial_sums_l3[i] <= partial_sums_l2[2*i] + partial_sums_l2[2*i + 1];
        end
        for (i = 0; i < PAD8; i = i + 1) begin
            partial_sums_l4[i] <= partial_sums_l3[2*i] + partial_sums_l3[2*i + 1];
        end
        for (i = 0; i < PAD4; i = i + 1) begin
            partial_sums_l5[i] <= partial_sums_l4[2*i] + partial_sums_l4[2*i + 1];
        end
        for (i = 0; i < PAD2; i = i + 1) begin
            partial_sums_l6[i] <= partial_sums_l5[2*i] + partial_sums_l5[2*i + 1];
        end
        partial_sums_l7 <= partial_sums_l6[0] + partial_sums_l6[1];

        // Optional extra payload-only delay stages to realize PIPE_LATENCY > 8
        if (PIPE_LATENCY > 8) begin
            extra_pipe[0] <= partial_sums_l7;
            for (i = 1; i < (PIPE_LATENCY - 8); i = i + 1) begin
                extra_pipe[i] <= extra_pipe[i-1];
            end
        end
    end

    generate
        if (PIPE_LATENCY == 8) begin : g_final_direct
            assign final_acc = partial_sums_l7;
        end else begin : g_final_delayed
            assign final_acc = extra_pipe[PIPE_LATENCY-9];
        end
    endgenerate

    assign sum_out = {{(OUT_W-ACC_W){final_acc[ACC_W-1]}}, final_acc};

endmodule
