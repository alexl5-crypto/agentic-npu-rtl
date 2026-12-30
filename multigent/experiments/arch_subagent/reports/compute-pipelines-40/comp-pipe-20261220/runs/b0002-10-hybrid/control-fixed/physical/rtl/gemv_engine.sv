module gemv_engine #(
    parameter int GEMV_ROWS = 128,
    parameter int GEMV_LANES = 8,
    parameter int GEMV_K = 1024,
    parameter int K_MAX_SUPPORTED = 2048
) (
    input  logic clk,
    input  logic rst,
    input  logic load_valid,
    input  logic load_operand_sel,
    input  logic [($clog2(GEMV_ROWS)>0?$clog2(GEMV_ROWS):1)-1:0] load_row_idx,
    input  logic [($clog2(K_MAX_SUPPORTED/GEMV_LANES)>0?$clog2(K_MAX_SUPPORTED/GEMV_LANES):1)-1:0] load_addr_step,
    input  logic [511:0] load_data_word,
    input  logic start_pulse,
    input  logic clear_accum,
    input  logic read_req_valid,
    input  logic [($clog2(GEMV_ROWS)>0?$clog2(GEMV_ROWS):1)-1:0] read_row_idx,
    output logic signed [47:0] read_data_s48,
    output logic read_data_valid,
    output logic busy,
    output logic done_pulse,
    output logic error_sticky
);
    localparam int K_GROUPS = GEMV_K / GEMV_LANES;
    localparam int STEP_W = (K_GROUPS > 1) ? $clog2(K_GROUPS+1) : 1;
    localparam int TOTAL_CYCLES = K_GROUPS + 8;
    localparam int TOTAL_W = (TOTAL_CYCLES > 1) ? $clog2(TOTAL_CYCLES+1) : 1;
    localparam int ROW_W = (GEMV_ROWS > 1) ? $clog2(GEMV_ROWS) : 1;
    localparam int ADDR_W = ((K_MAX_SUPPORTED/GEMV_LANES) > 1) ? $clog2(K_MAX_SUPPORTED/GEMV_LANES) : 1;
    localparam int WORD_W = 16*GEMV_LANES;

    localparam int GROUP_SZ = 4;
    localparam int ROW_GROUPS = (GEMV_ROWS + GROUP_SZ - 1) / GROUP_SZ;
    localparam int GROUP_W = (ROW_GROUPS > 1) ? $clog2(ROW_GROUPS) : 1;
    localparam int MERGE_LEVELS = (ROW_GROUPS > 1) ? $clog2(ROW_GROUPS) : 0;
    localparam int READ_PIPE_STAGES = 1 + MERGE_LEVELS;
    localparam int MERGE_STAGE_DIM = (MERGE_LEVELS > 0) ? MERGE_LEVELS : 1;

    logic [STEP_W-1:0] step_count;
    logic [TOTAL_W-1:0] total_count;
    logic [ADDR_W-1:0] rd_addr_step;
    logic reduce_in_valid;

    logic [WORD_W-1:0] x_rd_word;
    logic [WORD_W-1:0] w_rd_word [0:GEMV_ROWS-1];

    logic signed [47:0] accum [0:GEMV_ROWS-1];

    logic sum_valid [0:GEMV_ROWS-1];
    logic signed [34:0] sum_out [0:GEMV_ROWS-1];

    logic [READ_PIPE_STAGES-1:0] read_valid_pipe;
    logic [GROUP_W-1:0] read_group_pipe [0:READ_PIPE_STAGES-1];
    logic signed [47:0] leaf_stage_data [0:ROW_GROUPS-1];
    logic signed [47:0] merge_stage_data [0:MERGE_STAGE_DIM-1][0:ROW_GROUPS-1];
    logic signed [47:0] read_tree_final;

    wire compute_rd_en = busy && (step_count < K_GROUPS);

    wire x_we = load_valid && load_operand_sel && (load_addr_step < K_GROUPS);
    wire x_re = compute_rd_en && (rd_addr_step < K_GROUPS);

    (* keep_hierarchy = "yes" *) gemv_operand_bank #(
        .W(WORD_W),
        .D(K_GROUPS),
        .A(ADDR_W)
    ) u_x_bank (
        .clk(clk),
        .we(x_we),
        .re(x_re),
        .wa(load_addr_step),
        .ra(rd_addr_step),
        .di(load_data_word[WORD_W-1:0]),
        .q(x_rd_word)
    );

    genvar r;
    generate
        for (r = 0; r < GEMV_ROWS; r++) begin : G_W_ROW
            wire w_we = load_valid && !load_operand_sel && (load_row_idx == r[ROW_W-1:0]) && (load_addr_step < K_GROUPS);
            wire w_re = compute_rd_en && (rd_addr_step < K_GROUPS);

            (* keep_hierarchy = "yes" *) gemv_operand_bank #(
                .W(WORD_W),
                .D(K_GROUPS),
                .A(ADDR_W)
            ) u_w_bank (
                .clk(clk),
                .we(w_we),
                .re(w_re),
                .wa(load_addr_step),
                .ra(rd_addr_step),
                .di(load_data_word[WORD_W-1:0]),
                .q(w_rd_word[r])
            );

            logic signed [31:0] p0,p1,p2,p3,p4,p5,p6,p7;
            always_comb begin
                p0 = $signed(w_rd_word[r][ 15:  0]) * $signed(x_rd_word[ 15:  0]);
                p1 = $signed(w_rd_word[r][ 31: 16]) * $signed(x_rd_word[ 31: 16]);
                p2 = $signed(w_rd_word[r][ 47: 32]) * $signed(x_rd_word[ 47: 32]);
                p3 = $signed(w_rd_word[r][ 63: 48]) * $signed(x_rd_word[ 63: 48]);
                p4 = $signed(w_rd_word[r][ 79: 64]) * $signed(x_rd_word[ 79: 64]);
                p5 = $signed(w_rd_word[r][ 95: 80]) * $signed(x_rd_word[ 95: 80]);
                p6 = $signed(w_rd_word[r][111: 96]) * $signed(x_rd_word[111: 96]);
                p7 = $signed(w_rd_word[r][127:112]) * $signed(x_rd_word[127:112]);
            end

            gemv_reduce8 u_reduce8 (
                .clk(clk),
                .rst(rst),
                .in_valid(reduce_in_valid),
                .prod0(p0), .prod1(p1), .prod2(p2), .prod3(p3),
                .prod4(p4), .prod5(p5), .prod6(p6), .prod7(p7),
                .sum_valid(sum_valid[r]),
                .sum_out(sum_out[r])
            );

            always_ff @(posedge clk) begin
                if (rst) begin
                    accum[r] <= '0;
                end else begin
                    if (start_pulse && !busy && clear_accum) accum[r] <= '0;
                    else if (sum_valid[r]) accum[r] <= accum[r] + {{13{sum_out[r][34]}}, sum_out[r]};
                end
            end
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done_pulse <= 1'b0;
            error_sticky <= 1'b0;
            step_count <= '0;
            total_count <= '0;
            rd_addr_step <= '0;
            reduce_in_valid <= 1'b0;
        end else begin
            done_pulse <= 1'b0;

            if (load_valid && busy) error_sticky <= 1'b1;

            if (start_pulse) begin
                if (busy) begin
                    error_sticky <= 1'b1;
                end else begin
                    busy <= 1'b1;
                    step_count <= '0;
                    total_count <= '0;
                    rd_addr_step <= '0;
                    reduce_in_valid <= 1'b0;
                end
            end else if (busy) begin
                total_count <= total_count + 1'b1;
                if (step_count < K_GROUPS) begin
                    rd_addr_step <= step_count[ADDR_W-1:0] + 1'b1;
                    step_count <= step_count + 1'b1;
                    reduce_in_valid <= 1'b1;
                end else begin
                    reduce_in_valid <= 1'b0;
                end

                if (total_count == TOTAL_CYCLES-1) begin
                    busy <= 1'b0;
                    done_pulse <= 1'b1;
                    reduce_in_valid <= 1'b0;
                end
            end else begin
                reduce_in_valid <= 1'b0;
            end
        end
    end

    integer rv;
    always_ff @(posedge clk) begin
        if (rst) begin
            read_valid_pipe <= '0;
        end else begin
            read_valid_pipe[0] <= read_req_valid;
            read_group_pipe[0] <= (read_row_idx >> 2);
            for (rv = 1; rv < READ_PIPE_STAGES; rv++) begin
                read_valid_pipe[rv] <= read_valid_pipe[rv-1];
                read_group_pipe[rv] <= read_group_pipe[rv-1];
            end
        end
    end

    genvar g;
    generate
        for (g = 0; g < ROW_GROUPS; g++) begin : G_READ_LEAF
            localparam int BASE = g * GROUP_SZ;
            logic signed [47:0] cand [0:3];

            genvar lr;
            for (lr = 0; lr < 4; lr++) begin : G_CAND
                localparam int RIDX = BASE + lr;
                if (RIDX < GEMV_ROWS) begin : G_VALID
                    assign cand[lr] = accum[RIDX];
                end else begin : G_PAD
                    assign cand[lr] = '0;
                end
            end

            always_ff @(posedge clk) begin
                logic [1:0] off;
                logic signed [47:0] sel;
                sel = '0;
                if ((read_row_idx >= BASE) && (read_row_idx < (BASE + GROUP_SZ))) begin
                    off = read_row_idx - BASE;
                    case (off)
                        2'd0: sel = cand[0];
                        2'd1: sel = cand[1];
                        2'd2: sel = cand[2];
                        2'd3: sel = cand[3];
                        default: sel = '0;
                    endcase
                end
                leaf_stage_data[g] <= sel;
            end
        end
    endgenerate

    genvar ml, mn;
    generate
        for (ml = 0; ml < MERGE_LEVELS; ml++) begin : G_READ_MERGE_LEVEL
            localparam int PREV_N = (ROW_GROUPS + (1 << ml) - 1) / (1 << ml);
            localparam int NEXT_N = (PREV_N + 1) / 2;
            localparam int SPAN = (1 << ml);
            for (mn = 0; mn < NEXT_N; mn++) begin : G_READ_MERGE_NODE
                localparam int LEFT_IDX = 2*mn;
                localparam int RIGHT_IDX = 2*mn + 1;
                localparam bit RIGHT_EXISTS = (RIGHT_IDX < PREV_N);
                localparam int RIGHT_BASE = (2*mn + 1) * SPAN;
                if (ml == 0) begin : G_FROM_LEAF
                    always_ff @(posedge clk) begin
                        if (RIGHT_EXISTS && (read_group_pipe[ml] >= RIGHT_BASE)) begin
                            merge_stage_data[ml][mn] <= leaf_stage_data[RIGHT_IDX];
                        end else begin
                            merge_stage_data[ml][mn] <= leaf_stage_data[LEFT_IDX];
                        end
                    end
                end else begin : G_FROM_MERGE
                    always_ff @(posedge clk) begin
                        if (RIGHT_EXISTS && (read_group_pipe[ml] >= RIGHT_BASE)) begin
                            merge_stage_data[ml][mn] <= merge_stage_data[ml-1][RIGHT_IDX];
                        end else begin
                            merge_stage_data[ml][mn] <= merge_stage_data[ml-1][LEFT_IDX];
                        end
                    end
                end
            end
        end
    endgenerate

    generate
        if (MERGE_LEVELS > 0) begin : G_READ_FINAL_M
            assign read_tree_final = merge_stage_data[MERGE_LEVELS-1][0];
        end else begin : G_READ_FINAL_L
            assign read_tree_final = leaf_stage_data[0];
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            read_data_valid <= 1'b0;
            read_data_s48 <= '0;
        end else begin
            read_data_valid <= read_valid_pipe[READ_PIPE_STAGES-1];
            read_data_s48 <= read_tree_final;
        end
    end

endmodule
