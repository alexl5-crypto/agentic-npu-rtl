module compute_top #(
    parameter int MAX_PACKET_BYTES          = 1024,
    parameter int MAX_INPUT_BYTES_PER_BEAT = 8,
    parameter int MAX_OUTPUT_PAIRS_PER_BEAT= 8,
    parameter int MAX_RUN_LENGTH            = 255,
    parameter int TAG_WIDTH                 = 16,
    parameter int OUTPUT_FIFO_BEATS         = 16
) (
    input  logic                 clk,
    input  logic                 rst,
    input  logic                 in_valid,
    output logic                 in_ready,
    input  logic [63:0]          in_data,
    input  logic [3:0]           in_count,
    input  logic                 in_last,
    input  logic [15:0]          in_tag,
    output logic                 out_valid,
    input  logic                 out_ready,
    output logic [127:0]         out_pairs,
    output logic [3:0]           out_count,
    output logic                 out_last,
    output logic [15:0]          out_tag
);

    rle8_core #(
        .MAX_PACKET_BYTES(MAX_PACKET_BYTES),
        .MAX_INPUT_BYTES_PER_BEAT(MAX_INPUT_BYTES_PER_BEAT),
        .MAX_OUTPUT_PAIRS_PER_BEAT(MAX_OUTPUT_PAIRS_PER_BEAT),
        .MAX_RUN_LENGTH(MAX_RUN_LENGTH),
        .TAG_WIDTH(TAG_WIDTH),
        .OUTPUT_FIFO_BEATS(OUTPUT_FIFO_BEATS)
    ) u_rle8_core (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .in_count(in_count),
        .in_last(in_last),
        .in_tag(in_tag),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_pairs(out_pairs),
        .out_count(out_count),
        .out_last(out_last),
        .out_tag(out_tag)
    );

endmodule
