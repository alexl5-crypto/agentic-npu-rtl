module compute_top #(
    parameter int RECORD_COUNT      = 32,
    parameter int KEY_WIDTH         = 16,
    parameter int PAYLOAD_WIDTH     = 16,
    parameter int TAG_WIDTH         = 16,
    parameter int LANE_INDEX_WIDTH  = 5,
    parameter int SORT_STAGE_COUNT  = 15,
    parameter int PIPELINE_DEPTH    = 16
) (
    input  logic                               clk,
    input  logic                               rst,
    input  logic                               in_valid,
    output logic                               in_ready,
    input  logic [RECORD_COUNT*KEY_WIDTH-1:0]  in_keys,
    input  logic [RECORD_COUNT*PAYLOAD_WIDTH-1:0] in_payloads,
    input  logic [TAG_WIDTH-1:0]               in_tag,
    output logic                               out_valid,
    input  logic                               out_ready,
    output logic [RECORD_COUNT*KEY_WIDTH-1:0]  out_keys,
    output logic [RECORD_COUNT*PAYLOAD_WIDTH-1:0] out_payloads,
    output logic [TAG_WIDTH-1:0]               out_tag
);

    cp_p3_stable_sort #(.LOG_N(LANE_INDEX_WIDTH),.KW(KEY_WIDTH),
      .PW(PAYLOAD_WIDTH),.TW(TAG_WIDTH)) network(.*);

endmodule
