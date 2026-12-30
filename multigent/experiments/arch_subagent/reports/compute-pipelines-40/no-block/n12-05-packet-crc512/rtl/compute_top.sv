module compute_top #(
    parameter int unsigned BEAT_WIDTH_BITS             = 512,
    parameter int unsigned CRC_WIDTH_BITS              = 32,
    parameter int unsigned TAG_WIDTH_BITS              = 16,
    parameter int unsigned MAX_PACKET_BEATS            = 16,
    parameter int unsigned RESULT_LATENCY_BOUND_CYCLES = 16
) (
    input  logic                      clk,
    input  logic                      rst,
    input  logic                      in_valid,
    output logic                      in_ready,
    input  logic [BEAT_WIDTH_BITS-1:0] in_data,
    input  logic                      in_last,
    input  logic [TAG_WIDTH_BITS-1:0] in_tag,
    output logic                      out_valid,
    input  logic                      out_ready,
    output logic [CRC_WIDTH_BITS-1:0] out_crc,
    output logic [TAG_WIDTH_BITS-1:0] out_tag
);

    logic [CRC_WIDTH_BITS-1:0]  crc_curr_w;
    logic [BEAT_WIDTH_BITS-1:0] crc_data_beat_w;
    logic [CRC_WIDTH_BITS-1:0]  crc_next_w;

    packet_crc_core #(
        .BEAT_WIDTH_BITS(BEAT_WIDTH_BITS),
        .CRC_WIDTH_BITS(CRC_WIDTH_BITS),
        .TAG_WIDTH_BITS(TAG_WIDTH_BITS),
        .MAX_PACKET_BEATS(MAX_PACKET_BEATS)
    ) u_packet_crc_core (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .in_last(in_last),
        .in_tag(in_tag),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_crc(out_crc),
        .out_tag(out_tag),
        .crc_curr(crc_curr_w),
        .crc_data_beat(crc_data_beat_w),
        .crc_next(crc_next_w)
    );

    crc512_update_comb #(
        .BEAT_WIDTH_BITS(BEAT_WIDTH_BITS),
        .CRC_WIDTH_BITS(CRC_WIDTH_BITS)
    ) u_crc512_update_comb (
        .crc_in(crc_curr_w),
        .data_in(crc_data_beat_w),
        .crc_out(crc_next_w)
    );

endmodule
