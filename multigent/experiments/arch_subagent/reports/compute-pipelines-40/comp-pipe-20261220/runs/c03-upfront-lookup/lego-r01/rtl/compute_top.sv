module compute_top #(
    parameter int BANK_COUNT = 64,
    parameter int ENTRY_COUNT = 256,
    parameter int WORD_WIDTH = 128,
    parameter int TAG_WIDTH = 16,
    parameter int BANK_IDX_WIDTH = 6,
    parameter int ADDR_WIDTH = 8,
    parameter int MAX_OUTSTANDING = 16,
    parameter int QUERY_ACCEPT_TO_OUTPUT_LATENCY = 2
) (
    input  logic                      clk,
    input  logic                      rst,
    input  logic                      load_valid,
    output logic                      load_ready,
    input  logic [BANK_IDX_WIDTH-1:0] load_bank,
    input  logic [ADDR_WIDTH-1:0]     load_addr,
    input  logic [WORD_WIDTH-1:0]     load_word,
    input  logic                      qry_valid,
    output logic                      qry_ready,
    input  logic [BANK_IDX_WIDTH-1:0] qry_bank,
    input  logic [ADDR_WIDTH-1:0]     qry_addr,
    input  logic [TAG_WIDTH-1:0]      qry_tag,
    output logic                      out_valid,
    input  logic                      out_ready,
    output logic [WORD_WIDTH-1:0]     out_word,
    output logic [TAG_WIDTH-1:0]      out_tag
);
    cp_p4_feature_lookup lookup (.*);
endmodule
