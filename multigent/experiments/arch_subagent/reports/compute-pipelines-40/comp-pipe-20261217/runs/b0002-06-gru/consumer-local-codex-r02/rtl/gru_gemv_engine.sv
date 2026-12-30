module gru_gemv_engine #(
    parameter int ROWS = 96,
    parameter int LANES = 16,
    parameter int K = 1024,
    parameter int K_WORDS = 64,
    parameter int ACC_W = 48,
    parameter int PIPE_DOT_LAT = 4
) (
    input  logic                  clk,
    input  logic                  rst,
    input  logic                  start_pulse,
    input  logic                  clear_accum,
    input  logic                  wr_fire,
    input  logic [1:0]            wr_operand_kind,
    input  logic [6:0]            wr_row_idx,
    input  logic [5:0]            wr_word_addr,
    input  logic [255:0]          wr_data_256,
    input  logic                  read_req_valid,
    output logic                  read_req_ready,
    input  logic [6:0]            read_req_row,
    output logic                  read_rsp_valid,
    input  logic                  read_rsp_ready,
    output logic [63:0]           read_rsp_data,
    output logic                  busy,
    output logic                  done,
    output logic                  error_set
);

    localparam int GROUP_ROWS = 8;
    localparam int GROUPS = ROWS/GROUP_ROWS;
    localparam int LATENCY = K_WORDS + 6;
    localparam int COUNT_W = $clog2(LATENCY+1);
    localparam int GROUP_W = $clog2(GROUPS);
    logic [COUNT_W-1:0] elapsed;
    wire launch = start_pulse && !busy;
    wire issue = launch || (busy && elapsed < COUNT_W'(K_WORDS));
    wire write_vector = !rst && wr_fire && wr_operand_kind == 0;
    wire write_weight = !rst && wr_fire && wr_operand_kind == 1;
    wire accept_read = read_req_valid && read_req_ready;
    logic [GROUP_W-1:0] reply_group;
    logic signed [ACC_W-1:0] leaf [GROUPS];

    // The archived interface already qualifies writes and legal row numbers.
    assign error_set = start_pulse && busy;
    assign read_req_ready = done && !read_rsp_valid;
    assign read_rsp_data = 64'($signed(leaf[reply_group]));
    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 0;
            done <= 0;
            elapsed <= 0;
            read_rsp_valid <= 0;
        end else begin
            if (launch) begin
                busy <= 1;
                done <= 0;
                elapsed <= COUNT_W'(1);
            end else if (busy) begin
                if (elapsed == COUNT_W'(LATENCY)) begin
                    busy <= 0;
                    done <= 1;
                    elapsed <= 0;
                end else elapsed <= elapsed + 1'b1;
            end
            if (read_rsp_valid && read_rsp_ready) read_rsp_valid <= 0;
            if (accept_read) begin
                reply_group <= read_req_row[6:3];
                read_rsp_valid <= 1;
            end
        end
    end

    // Word zero is prefetched while idle. This allows the launch edge to be
    // the first read and leaves seven clocks from the final read to commit.
    // Legal loads precede the start. A simultaneous word-zero write also
    // forwards its newly accepted value into the first compute word.
    logic [255:0] vector_read, forwarded_data;
    logic vector_valid, forward_vector;
    if (K_WORDS == 64) begin : g_vector_bank
        (* ram_style = "block" *) logic [255:0] memory [0:K_WORDS-1];
        always_ff @(posedge clk) begin
            if (write_vector) memory[wr_word_addr] <= wr_data_256;
            vector_read <= memory[elapsed[5:0]];
        end
    end
    always_ff @(posedge clk) begin
        forwarded_data <= wr_data_256;
        forward_vector <= launch && write_vector && wr_word_addr == 0;
        vector_valid <= !rst && issue;
    end
    wire [GROUPS*256-1:0] group_words;
    wire [GROUPS-1:0] group_valid;
    cp_operand_broadcast #(.WORD_W(256), .GROUPS(GROUPS)) u_broadcast (
        .clk(clk), .rst(rst), .in_valid(vector_valid),
        .in_word(forward_vector ? forwarded_data : vector_read),
        .group_words(group_words), .group_valid(group_valid)
    );

    for (genvar g=0;g<GROUPS;g++) begin : g_group
        // Each group advances its own memory address and owns the final
        // commit pulse. No global enable on products, sums or read data.
        (* equivalent_register_removal = "no" *) logic [5:0] address;
        (* equivalent_register_removal = "no" *) logic clear_q;
        (* equivalent_register_removal = "no", shreg_extract = "no" *) logic [4:0] tokens;
        (* use_dsp = "no" *) logic signed [ACC_W-1:0] accum [GROUP_ROWS];
        always_ff @(posedge clk) begin
            if (rst || !issue) address <= 0;
            else address <= address + 1'b1;
            clear_q <= !rst && launch && (clear_accum || !done);
            if (rst) tokens <= '0;
            else tokens <= {tokens[3:0], group_valid[g]};
            if (accept_read) leaf[g] <= accum[read_req_row[2:0]];
        end

        for (genvar r=0;r<GROUP_ROWS;r++) begin : g_row
            localparam int ROW_ID = g*GROUP_ROWS+r;
            (* ram_style = "block" *) logic [255:0] memory [0:K_WORDS-1];
            logic [255:0] weight_read, weight_aligned;
            logic forward_weight;
            wire row_write = write_weight && wr_row_idx == 7'(ROW_ID);
            wire signed [35:0] partial;
            always_ff @(posedge clk) begin
                if (row_write) memory[wr_word_addr] <= wr_data_256;
                weight_read <= memory[address];
                forward_weight <= launch && row_write && wr_word_addr == 0;
                weight_aligned <= forward_weight ? forwarded_data : weight_read;
            end
            cp_p2_gru_dot16 u_dot (
                .clk(clk), .vector_word(group_words[g*256 +: 256]),
                .weight_word(weight_aligned), .partial(partial)
            );
            always_ff @(posedge clk) begin
                if (clear_q) accum[r] <= '0;
                else if (tokens[4]) accum[r] <= accum[r] + ACC_W'($signed(partial));
            end
        end
    end

    if (ROWS!=96 || LANES!=16 || K!=1024 || K_WORDS!=64 || ACC_W!=48 || PIPE_DOT_LAT!=4) begin : g_bad
        initial $fatal(1,"The B2 GRU schedule requires the archived dimensions");
    end
endmodule
