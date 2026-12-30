module compute_top #(
    parameter int NUM_CANDIDATES = 2,
    parameter int NUM_FEATURES   = 80,
    parameter int PAD_FEATURES   = 128,
    parameter int LANE_W         = 16,
    parameter int PROD_W         = 32,
    parameter int ACC_W          = 39,
    parameter int OUT_W          = 48,
    parameter int PIPE_LATENCY   = 8
) (
    input  logic                                   clk,
    input  logic                                   rst,
    input  logic                                   in_valid,
    input  logic [NUM_FEATURES*LANE_W-1:0]        q_flat,
    input  logic [NUM_CANDIDATES*NUM_FEATURES*LANE_W-1:0] keys_flat,
    input  logic [15:0]                            in_tag,
    output logic                                   out_valid,
    output logic [NUM_CANDIDATES*OUT_W-1:0]       out_sums,
    output logic [15:0]                            out_tag
);

    localparam int VEC_W = NUM_FEATURES * LANE_W;

    logic in_fire;
    logic signed [OUT_W-1:0] head_sum [0:NUM_CANDIDATES-1];

    assign in_fire = in_valid && !rst;

    genvar h;
    generate
        for (h = 0; h < NUM_CANDIDATES; h = h + 1) begin : g_heads
            head_dot80_pipeline #(
                .NUM_FEATURES (NUM_FEATURES),
                .PAD_FEATURES (PAD_FEATURES),
                .LANE_W       (LANE_W),
                .PROD_W       (PROD_W),
                .ACC_W        (ACC_W),
                .OUT_W        (OUT_W),
                .PIPE_LATENCY (PIPE_LATENCY)
            ) u_head_dot80_pipeline (
                .clk     (clk),
                .q_vec   (q_flat),
                .k_vec   (keys_flat[h*VEC_W +: VEC_W]),
                .sum_out (head_sum[h])
            );

            assign out_sums[h*OUT_W +: OUT_W] = head_sum[h];
        end
    endgenerate

    valid_tag_pipeline #(
        .PIPE_LATENCY(PIPE_LATENCY)
    ) u_valid_tag_pipeline (
        .clk      (clk),
        .rst      (rst),
        .in_fire  (in_fire),
        .in_tag   (in_tag),
        .out_valid(out_valid),
        .out_tag  (out_tag)
    );

endmodule
