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

    cp_p3_crc512 #(.TAG(TAG_WIDTH_BITS)) core(.*);

endmodule
