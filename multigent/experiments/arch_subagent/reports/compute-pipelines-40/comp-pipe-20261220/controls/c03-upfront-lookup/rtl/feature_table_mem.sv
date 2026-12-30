module feature_table_mem #(
    parameter int BANK_COUNT = 64,
    parameter int ENTRY_COUNT = 256,
    parameter int WORD_WIDTH = 128,
    parameter int BANK_IDX_WIDTH = 6,
    parameter int ADDR_WIDTH = 8
) (
    input  logic                      clk,
    input  logic                      wr_en,
    input  logic [BANK_IDX_WIDTH-1:0] wr_bank,
    input  logic [ADDR_WIDTH-1:0]     wr_addr,
    input  logic [WORD_WIDTH-1:0]     wr_word,
    input  logic                      rd_en,
    input  logic [BANK_IDX_WIDTH-1:0] rd_bank,
    input  logic [ADDR_WIDTH-1:0]     rd_addr,
    output logic [WORD_WIDTH-1:0]     rd_word
);

    logic [WORD_WIDTH-1:0] mem [0:BANK_COUNT-1][0:ENTRY_COUNT-1];

    always_ff @(posedge clk) begin
        if (wr_en) begin
            mem[wr_bank][wr_addr] <= wr_word;
        end
        if (rd_en) begin
            rd_word <= mem[rd_bank][rd_addr];
        end
    end

endmodule
