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

    localparam int OUTSTANDING_W = (MAX_OUTSTANDING <= 1) ? 1 : $clog2(MAX_OUTSTANDING + 1);

    logic [OUTSTANDING_W-1:0] outstanding_count;

    logic                      mem_rd_en;
    logic [WORD_WIDTH-1:0]     mem_rd_word;

    logic                      query_d1_valid;
    logic [TAG_WIDTH-1:0]      query_d1_tag;

    logic                      read_pipe_valid;
    logic [WORD_WIDTH-1:0]     read_pipe_word;
    logic [TAG_WIDTH-1:0]      read_pipe_tag;

    logic                      fifo_push_ready;
    logic                      fifo_pop_valid;
    logic [WORD_WIDTH-1:0]     fifo_pop_word;
    logic [TAG_WIDTH-1:0]      fifo_pop_tag;
    logic [OUTSTANDING_W-1:0]  fifo_count;

    logic load_accept;
    logic qry_accept;
    logic out_fire;

    assign load_ready = (!rst) && (outstanding_count == '0);
    assign qry_ready  = (!rst) && (outstanding_count < MAX_OUTSTANDING) && !((outstanding_count == '0) && load_valid);

    assign load_accept = load_valid && load_ready && (!rst);
    assign qry_accept  = qry_valid  && qry_ready  && (!rst);

    assign mem_rd_en = qry_accept;

    assign out_valid = (!rst) && fifo_pop_valid;
    assign out_word  = fifo_pop_word;
    assign out_tag   = fifo_pop_tag;
    assign out_fire  = out_valid && out_ready && (!rst);

    feature_table_mem #(
        .BANK_COUNT(BANK_COUNT),
        .ENTRY_COUNT(ENTRY_COUNT),
        .WORD_WIDTH(WORD_WIDTH),
        .BANK_IDX_WIDTH(BANK_IDX_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH)
    ) u_feature_table_mem (
        .clk(clk),
        .wr_en(load_accept),
        .wr_bank(load_bank),
        .wr_addr(load_addr),
        .wr_word(load_word),
        .rd_en(mem_rd_en),
        .rd_bank(qry_bank),
        .rd_addr(qry_addr),
        .rd_word(mem_rd_word)
    );

    response_fifo #(
        .WORD_WIDTH(WORD_WIDTH),
        .TAG_WIDTH(TAG_WIDTH),
        .MAX_OUTSTANDING(MAX_OUTSTANDING)
    ) u_response_fifo (
        .clk(clk),
        .rst(rst),
        .push_valid(read_pipe_valid),
        .push_ready(fifo_push_ready),
        .push_word(read_pipe_word),
        .push_tag(read_pipe_tag),
        .pop_ready(out_ready && (!rst)),
        .pop_valid(fifo_pop_valid),
        .pop_word(fifo_pop_word),
        .pop_tag(fifo_pop_tag),
        .count(fifo_count)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            outstanding_count <= '0;
            query_d1_valid    <= 1'b0;
            query_d1_tag      <= '0;
            read_pipe_valid   <= 1'b0;
            read_pipe_word    <= '0;
            read_pipe_tag     <= '0;
        end else begin
            case ({qry_accept, out_fire})
                2'b10: outstanding_count <= outstanding_count + {{(OUTSTANDING_W-1){1'b0}},1'b1};
                2'b01: outstanding_count <= outstanding_count - {{(OUTSTANDING_W-1){1'b0}},1'b1};
                default: outstanding_count <= outstanding_count;
            endcase

            query_d1_valid <= qry_accept;
            if (qry_accept) begin
                query_d1_tag <= qry_tag;
            end

            if (read_pipe_valid && fifo_push_ready) begin
                read_pipe_valid <= 1'b0;
            end

            if (query_d1_valid) begin
                read_pipe_valid <= 1'b1;
                read_pipe_word  <= mem_rd_word;
                read_pipe_tag   <= query_d1_tag;
            end
        end
    end

endmodule
