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

    localparam int KW_W = (K_WORDS <= 1) ? 1 : $clog2(K_WORDS + 1);
    localparam int DR_W = (PIPE_DOT_LAT <= 1) ? 1 : $clog2(PIPE_DOT_LAT + 1);

    typedef enum logic [1:0] {
        ST_IDLE    = 2'd0,
        ST_COMPUTE = 2'd1,
        ST_DRAIN   = 2'd2,
        ST_DONE    = 2'd3
    } state_t;

    state_t state;

    logic [KW_W-1:0] k_count;
    logic [DR_W-1:0] drain_count;

    logic compute_issue;
    logic issue_d1;

    (* ram_style = "block" *) logic [255:0] vec_mem [0:K_WORDS-1];
    logic [255:0] vec_rd_word;

    logic [255:0] wgt_rd_word [0:ROWS-1];

    logic signed [ACC_W-1:0] accum [0:ROWS-1];

    logic [ROWS-1:0]         dot_valid;
    logic signed [35:0]      dot_sum [0:ROWS-1];

    logic read_rsp_valid_r;
    logic [63:0] read_rsp_data_r;

    logic local_error_pulse;
    logic start_accept;
    logic idle_for_write;

    integer r;

    assign busy = (state == ST_COMPUTE) || (state == ST_DRAIN);
    assign idle_for_write = (state == ST_IDLE) || (state == ST_DONE);
    assign start_accept = start_pulse && idle_for_write;

    assign compute_issue = (state == ST_COMPUTE) && (k_count < K_WORDS);

    assign read_req_ready = (state == ST_DONE) && !read_rsp_valid_r;
    assign read_rsp_valid = read_rsp_valid_r;
    assign read_rsp_data  = read_rsp_data_r;

    assign error_set = local_error_pulse;

    always_ff @(posedge clk) begin
        if (wr_fire && idle_for_write && (wr_operand_kind == 2'd0) && (wr_word_addr < K_WORDS)) begin
            vec_mem[wr_word_addr] <= wr_data_256;
        end
        if (compute_issue) begin
            vec_rd_word <= vec_mem[k_count];
        end
    end

    genvar gi;
    generate
        for (gi = 0; gi < ROWS; gi++) begin : g_rows
            (* ram_style = "block" *) logic [255:0] wgt_mem [0:K_WORDS-1];

            always_ff @(posedge clk) begin
                if (wr_fire && idle_for_write && (wr_operand_kind == 2'd1) && (wr_row_idx == gi) && (wr_word_addr < K_WORDS)) begin
                    wgt_mem[wr_word_addr] <= wr_data_256;
                end
                if (compute_issue) begin
                    wgt_rd_word[gi] <= wgt_mem[k_count];
                end
            end

            gru_row_dot16 #(
                .LANES(LANES)
            ) u_row_dot16 (
                .clk(clk),
                .rst(rst),
                .in_valid(issue_d1),
                .vec_word(vec_rd_word),
                .wgt_word(wgt_rd_word[gi]),
                .out_valid(dot_valid[gi]),
                .partial_sum(dot_sum[gi])
            );
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= ST_IDLE;
            k_count <= '0;
            drain_count <= '0;
            done <= 1'b0;
            issue_d1 <= 1'b0;
            read_rsp_valid_r <= 1'b0;
            read_rsp_data_r <= 64'd0;
            local_error_pulse <= 1'b0;
        end else begin
            local_error_pulse <= 1'b0;
            issue_d1 <= compute_issue;

            if (start_pulse && !idle_for_write) begin
                local_error_pulse <= 1'b1;
            end

            if (wr_fire) begin
                if (!idle_for_write) begin
                    local_error_pulse <= 1'b1;
                end else if (!((wr_operand_kind == 2'd0) || (wr_operand_kind == 2'd1))) begin
                    local_error_pulse <= 1'b1;
                end else if ((wr_word_addr >= K_WORDS) || ((wr_operand_kind == 2'd1) && (wr_row_idx >= ROWS))) begin
                    local_error_pulse <= 1'b1;
                end
            end

            if (start_accept) begin
                state <= ST_COMPUTE;
                k_count <= '0;
                drain_count <= '0;
                done <= 1'b0;
                if (clear_accum) begin
                    for (r = 0; r < ROWS; r++) begin
                        accum[r] <= '0;
                    end
                end
            end else begin
                case (state)
                    ST_IDLE: begin
                        state <= ST_IDLE;
                    end
                    ST_COMPUTE: begin
                        if (k_count < K_WORDS) begin
                            k_count <= k_count + 1'b1;
                        end else begin
                            state <= ST_DRAIN;
                            drain_count <= '0;
                        end
                    end
                    ST_DRAIN: begin
                        if (drain_count < PIPE_DOT_LAT) begin
                            drain_count <= drain_count + 1'b1;
                        end else begin
                            state <= ST_DONE;
                            done <= 1'b1;
                        end
                    end
                    ST_DONE: begin
                        state <= ST_DONE;
                    end
                    default: begin
                        state <= ST_IDLE;
                    end
                endcase
            end

            for (r = 0; r < ROWS; r++) begin
                if (dot_valid[r]) begin
                    accum[r] <= accum[r] + $signed({{(ACC_W-36){dot_sum[r][35]}}, dot_sum[r]});
                end
            end

            if (read_rsp_valid_r && read_rsp_ready) begin
                read_rsp_valid_r <= 1'b0;
            end

            if (read_req_valid && read_req_ready) begin
                if (read_req_row < ROWS) begin
                    read_rsp_data_r <= {{(64-ACC_W){accum[read_req_row][ACC_W-1]}}, accum[read_req_row]};
                    read_rsp_valid_r <= 1'b1;
                end else begin
                    local_error_pulse <= 1'b1;
                end
            end
        end
    end

endmodule
