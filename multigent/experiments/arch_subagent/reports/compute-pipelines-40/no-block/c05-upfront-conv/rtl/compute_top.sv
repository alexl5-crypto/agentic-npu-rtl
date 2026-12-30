module compute_top #(
    parameter int TAP_COUNT            = 7,
    parameter int CHANNEL_COUNT        = 16,
    parameter int FILTER_COUNT         = 4,
    parameter int LANE_COUNT           = 112,
    parameter int REDUCTION_LEAF_COUNT = 128,
    parameter int MAX_PUBLIC_LATENCY   = 16
) (
    input  logic         clk,
    input  logic         rst,
    input  logic         in_valid,
    input  logic [1791:0] q_flat,
    input  logic [7167:0] keys_flat,
    input  logic [15:0]  in_tag,
    output logic         out_valid,
    output logic [191:0] out_sums,
    output logic [15:0]  out_tag
);

    logic         s0_valid;
    logic [1791:0] s0_q_flat;
    logic [7167:0] s0_keys_flat;
    logic [15:0]  s0_tag;

    logic          s1_valid;
    logic [14335:0] s1_products;
    logic [15:0]   s1_tag;

    input_stage_capture #(
        .LANE_COUNT  (LANE_COUNT),
        .FILTER_COUNT(FILTER_COUNT)
    ) u_input_stage_capture (
        .clk        (clk),
        .rst        (rst),
        .in_valid   (in_valid),
        .q_flat_in  (q_flat),
        .keys_flat_in(keys_flat),
        .tag_in     (in_tag),
        .s0_valid   (s0_valid),
        .s0_q_flat  (s0_q_flat),
        .s0_keys_flat(s0_keys_flat),
        .s0_tag     (s0_tag)
    );

    product_stage_4x112 #(
        .FILTER_COUNT(FILTER_COUNT),
        .LANE_COUNT  (LANE_COUNT)
    ) u_product_stage_4x112 (
        .clk        (clk),
        .rst        (rst),
        .s0_valid   (s0_valid),
        .s0_q_flat  (s0_q_flat),
        .s0_keys_flat(s0_keys_flat),
        .s0_tag     (s0_tag),
        .s1_valid   (s1_valid),
        .s1_products(s1_products),
        .s1_tag     (s1_tag)
    );

    reduction_pipeline_4filter #(
        .FILTER_COUNT        (FILTER_COUNT),
        .LANE_COUNT          (LANE_COUNT),
        .REDUCTION_LEAF_COUNT(REDUCTION_LEAF_COUNT)
    ) u_reduction_pipeline_4filter (
        .clk        (clk),
        .rst        (rst),
        .s1_valid   (s1_valid),
        .s1_products(s1_products),
        .s1_tag     (s1_tag),
        .out_valid  (out_valid),
        .out_sums   (out_sums),
        .out_tag    (out_tag)
    );

endmodule
