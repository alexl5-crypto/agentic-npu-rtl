module compute_top #(
    parameter int LANES = 96,
    parameter int HEADS = 4,
    parameter int ELEM_WIDTH = 16,
    parameter int PRODUCT_WIDTH = 32,
    parameter int SUM_WIDTH = 48,
    parameter int TAG_WIDTH = 16,
    parameter int PIPELINE_LATENCY_CYCLES = 10
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         in_valid,
    input  logic [LANES*ELEM_WIDTH-1:0]  q_flat,
    input  logic [HEADS*LANES*ELEM_WIDTH-1:0] keys_flat,
    input  logic [TAG_WIDTH-1:0]         in_tag,
    output logic                         out_valid,
    output logic [HEADS*SUM_WIDTH-1:0]   out_sums,
    output logic [TAG_WIDTH-1:0]         out_tag
);

    score_pipeline_core #(
        .LANES(LANES),
        .HEADS(HEADS),
        .ELEM_WIDTH(ELEM_WIDTH),
        .PRODUCT_WIDTH(PRODUCT_WIDTH),
        .SUM_WIDTH(SUM_WIDTH),
        .TAG_WIDTH(TAG_WIDTH),
        .PIPELINE_LATENCY_CYCLES(PIPELINE_LATENCY_CYCLES)
    ) u_score_pipeline_core (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .q_flat(q_flat),
        .keys_flat(keys_flat),
        .in_tag(in_tag),
        .out_valid(out_valid),
        .out_sums(out_sums),
        .out_tag(out_tag)
    );

endmodule
