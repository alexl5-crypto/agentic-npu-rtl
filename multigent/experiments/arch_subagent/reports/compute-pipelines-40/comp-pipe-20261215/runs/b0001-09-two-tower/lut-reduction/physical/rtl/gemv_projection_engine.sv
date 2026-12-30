module gemv_projection_engine #(
    parameter int ROWS                = 128,
    parameter int LANES               = 16,
    parameter int K                   = 512,
    parameter int K_WORDS             = 32,
    parameter int ACC_WIDTH           = 48,
    parameter int COMPUTE_PIPE_STAGES = 6,
    parameter int LOAD_DATA_WIDTH     = 512
) (
    input  logic                            clk,
    input  logic                            rst,
    input  logic                            start,
    input  logic                            load_valid,
    input  logic                            load_operand_sel,
    input  logic [$clog2(ROWS)-1:0]         load_group_idx,
    input  logic [$clog2(K_WORDS)-1:0]      load_addr,
    input  logic [LOAD_DATA_WIDTH-1:0]      load_data,
    input  logic                            read_req_valid,
    input  logic [$clog2(ROWS)-1:0]         read_req_row,
    output logic                            read_req_ready,
    output logic                            read_resp_valid,
    output logic signed [47:0]              read_resp_data,
    output logic                            busy,
    output logic                            done,
    output logic                            error_illegal_cmd
);

    localparam int ROW_W    = $clog2(ROWS);
    localparam int KW_W     = $clog2(K_WORDS);
    localparam int KWC_W    = $clog2(K_WORDS + 1);
    localparam int DRN_W    = $clog2(COMPUTE_PIPE_STAGES + 1);

    logic busy_r, done_r, err_r;
    logic issuing_r;
    logic [KWC_W-1:0] k_word_counter;
    logic [DRN_W-1:0] drain_counter;

    logic issue_fire;
    logic issue_fire_d1;

    (* ram_style = "block" *) logic signed [16*LANES-1:0] vector_mem [0:K_WORDS-1];
    logic signed [16*LANES-1:0] vec_rd_word;

    localparam int ROWS_PER_GROUP = 8;
    localparam int VECTOR_GROUPS = (ROWS + ROWS_PER_GROUP - 1)/ROWS_PER_GROUP;
    logic [VECTOR_GROUPS*16*LANES-1:0] vector_groups;
    logic [VECTOR_GROUPS-1:0] vector_group_valid;

    cp_operand_broadcast #(.WORD_W(16*LANES), .GROUPS(VECTOR_GROUPS)) vector_distribution (
        .clk, .rst, .in_valid(issue_fire_d1), .in_word(vec_rd_word),
        .group_valid(vector_group_valid), .group_words(vector_groups)
    );

    logic signed [16*LANES-1:0] wgt_rd_word [0:ROWS-1];

    logic signed [35:0] partial_sum [0:ROWS-1];
    logic               partial_valid [0:ROWS-1];
    logic signed [ACC_WIDTH-1:0] partial_ext [0:ROWS-1];

    (* use_dsp = "no" *) logic signed [ACC_WIDTH-1:0] accum [0:ROWS-1];

    logic read_pipe_valid;
    logic signed [47:0] read_pipe_data;

    integer r;

    assign issue_fire = busy_r && issuing_r;

    generate
        genvar ge;
        for (ge = 0; ge < ROWS; ge++) begin : gen_partial_ext
            assign partial_ext[ge] = {{(ACC_WIDTH-36){partial_sum[ge][35]}}, partial_sum[ge]};
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (load_valid && !busy_r && !load_operand_sel) begin
            vector_mem[load_addr] <= load_data[16*LANES-1:0];
        end
        if (issue_fire) begin
            vec_rd_word <= vector_mem[k_word_counter[KW_W-1:0]];
        end
    end

    generate
        genvar gr;
        for (gr = 0; gr < ROWS; gr++) begin : gen_rows
            (* ram_style = "block" *) logic signed [16*LANES-1:0] weight_mem [0:K_WORDS-1];

            always_ff @(posedge clk) begin
                if (load_valid && !busy_r && load_operand_sel && (load_group_idx == gr[ROW_W-1:0])) begin
                    weight_mem[load_addr] <= load_data[16*LANES-1:0];
                end
                if (issue_fire) begin
                    wgt_rd_word[gr] <= weight_mem[k_word_counter[KW_W-1:0]];
                end
            end

            gemv_row_mac16 #(
                .LANES(LANES)
            ) u_mac (
                .clk(clk),
                .rst(rst),
                .en(vector_group_valid[gr/ROWS_PER_GROUP]),
                .vec_word(vector_groups[(gr/ROWS_PER_GROUP)*16*LANES +: 16*LANES]),
                .wgt_word(wgt_rd_word[gr]),
                .out_valid(partial_valid[gr]),
                .partial_sum(partial_sum[gr])
            );
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            busy_r          <= 1'b0;
            done_r          <= 1'b0;
            err_r           <= 1'b0;
            issuing_r       <= 1'b0;
            k_word_counter  <= '0;
            drain_counter   <= '0;
            issue_fire_d1   <= 1'b0;
            read_pipe_valid <= 1'b0;
            read_pipe_data  <= '0;
            for (r = 0; r < ROWS; r++) begin
                accum[r] <= '0;
            end
        end else begin
            issue_fire_d1 <= issue_fire;

            read_pipe_valid <= 1'b0;
            if (read_req_valid) begin
                read_pipe_valid <= 1'b1;
                read_pipe_data  <= accum[read_req_row];
            end

            if (load_valid && busy_r) begin
                err_r <= 1'b1;
            end
            if (start && busy_r) begin
                err_r <= 1'b1;
            end

            if (start && !busy_r) begin
                busy_r         <= 1'b1;
                done_r         <= 1'b0;
                issuing_r      <= 1'b1;
                k_word_counter <= '0;
                drain_counter  <= '0;
                for (r = 0; r < ROWS; r++) begin
                    accum[r] <= '0;
                end
            end else if (busy_r) begin
                for (r = 0; r < ROWS; r++) begin
                    if (partial_valid[r]) begin
                        accum[r] <= accum[r] + partial_ext[r];
                    end
                end

                if (issuing_r) begin
                    if (k_word_counter == K_WORDS-1) begin
                        issuing_r      <= 1'b0;
                        k_word_counter <= K_WORDS;
                        drain_counter  <= COMPUTE_PIPE_STAGES;
                    end else begin
                        k_word_counter <= k_word_counter + 1'b1;
                    end
                end else begin
                    if (drain_counter != 0) begin
                        drain_counter <= drain_counter - 1'b1;
                    end else begin
                        busy_r    <= 1'b0;
                        done_r    <= 1'b1;
                        issuing_r <= 1'b0;
                    end
                end
            end
        end
    end

    assign read_req_ready    = ~rst;
    assign read_resp_valid   = read_pipe_valid;
    assign read_resp_data    = read_pipe_data;
    assign busy              = busy_r;
    assign done              = done_r;
    assign error_illegal_cmd = err_r;

endmodule
