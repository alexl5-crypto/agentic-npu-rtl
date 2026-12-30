module gemm_engine #(
    parameter int PE_ROWS             = 48,
    parameter int PE_COLS             = 48,
    parameter int PE_K                = 96,
    parameter int MAX_K_SUPPORTED     = 2048,
    parameter int OPERAND_BUFFERS     = 1,
    parameter int LANES_PER_LOAD_BEAT = 32,
    parameter int ACC_W               = 48,
    parameter int MAC_PIPE_STAGES     = 2
) (
    input  logic clk,
    input  logic rst,

    input  logic load_fire,
    input  logic [1:0] load_operand_sel,
    input  logic load_group_idx,
    input  logic load_bank_sel,
    input  logic [((MAX_K_SUPPORTED>1)?$clog2(MAX_K_SUPPORTED):1)-1:0] load_addr,
    input  logic [511:0] load_data,

    input  logic start_fire,
    input  logic start_bank_a_sel,
    input  logic start_bank_b_sel,
    input  logic start_clear_accum,

    output logic busy,
    output logic done,

    input  logic result_rd_en,
    input  logic [((PE_ROWS>1)?$clog2(PE_ROWS):1)-1:0] result_row,
    input  logic [((PE_COLS>1)?$clog2(PE_COLS):1)-1:0] result_col,
    output logic signed [ACC_W-1:0] result_data,
    output logic result_valid
);
    function automatic int reduce_nodes(input int base, input int stages);
        int n;
        int s;
        begin
            n = base;
            for (s = 0; s < stages; s++) begin
                n = (n + 1) / 2;
            end
            reduce_nodes = n;
        end
    endfunction

    function automatic int tree_levels(input int base);
        int n;
        int d;
        begin
            n = base;
            d = 0;
            while (n > 1) begin
                n = (n + 1) / 2;
                d = d + 1;
            end
            tree_levels = d;
        end
    endfunction

    localparam int ROW_W      = (PE_ROWS>1)?$clog2(PE_ROWS):1;
    localparam int COL_W      = (PE_COLS>1)?$clog2(PE_COLS):1;
    localparam int K_W        = (PE_K>1)?$clog2(PE_K+1):1;
    localparam int ADDR_W     = (MAX_K_SUPPORTED>1)?$clog2(MAX_K_SUPPORTED):1;
    localparam int RUN_CYCLES = PE_K + PE_ROWS + PE_COLS + MAC_PIPE_STAGES + 2;
    localparam int RUN_W      = (RUN_CYCLES>1)?$clog2(RUN_CYCLES+1):1;

    localparam int TILE_ROWS    = 4;
    localparam int TILE_COLS    = 4;
    localparam int ROW_TILES    = (PE_ROWS + TILE_ROWS - 1) / TILE_ROWS;
    localparam int COL_TILES    = (PE_COLS + TILE_COLS - 1) / TILE_COLS;
    localparam int COL_STAGES   = tree_levels(COL_TILES);
    localparam int ROW_STAGES   = tree_levels(ROW_TILES);
    localparam int READ_LATENCY = COL_STAGES + ROW_STAGES + 2;

    logic [RUN_W-1:0] run_count;
    logic [K_W-1:0]   k_count;
    logic             clear_accum_pending;
    logic             clear_accum_pulse;
    logic             read_issue;
    logic             read_valid_d;

    logic active_a_bank;
    logic active_b_bank;

    logic signed [15:0] a_rd_data [0:OPERAND_BUFFERS-1][0:PE_ROWS-1];
    logic signed [15:0] b_rd_data [0:OPERAND_BUFFERS-1][0:PE_COLS-1];

    logic signed [15:0] a_boundary [0:PE_ROWS-1];
    logic signed [15:0] b_boundary [0:PE_COLS-1];

    logic signed [15:0] a_fwd [0:PE_ROWS-1][0:PE_COLS-1];
    logic signed [15:0] b_fwd [0:PE_ROWS-1][0:PE_COLS-1];
    logic               v_fwd [0:PE_ROWS-1][0:PE_COLS-1];
    logic signed [ACC_W-1:0] acc_mat [0:PE_ROWS-1][0:PE_COLS-1];

    logic req_v_q;
    logic [ROW_W-1:0] rd_row_q;
    logic [COL_W-1:0] rd_col_q;
    logic [READ_LATENCY-1:0] valid_pipe;

    logic signed [ACC_W-1:0] leaf_data [0:ROW_TILES-1][0:COL_TILES-1];
    logic                    leaf_hit  [0:ROW_TILES-1][0:COL_TILES-1];

    logic signed [ACC_W-1:0] col_data [0:ROW_TILES-1][0:COL_STAGES][0:COL_TILES-1];
    logic                    col_hit  [0:ROW_TILES-1][0:COL_STAGES][0:COL_TILES-1];

    logic signed [ACC_W-1:0] row_data [0:ROW_STAGES][0:ROW_TILES-1];
    logic                    row_hit  [0:ROW_STAGES][0:ROW_TILES-1];

    // A request accepted on the same edge as start samples the old
    // accumulator at the readout leaf two clocks later. Issue the first
    // RAM read on that edge and let the leaf sample before the NBA clear.
    assign read_issue = busy && !clear_accum_pending && (k_count < K_W'(PE_K));

    always_ff @(posedge clk) begin
        if (rst) begin
            busy              <= 1'b0;
            done              <= 1'b0;
            run_count         <= '0;
            k_count           <= '0;
            clear_accum_pending <= 1'b0;
            clear_accum_pulse <= 1'b0;
            active_a_bank     <= 1'b0;
            active_b_bank     <= 1'b0;
            read_valid_d      <= 1'b0;
        end else begin
            clear_accum_pending <= 1'b0;
            clear_accum_pulse <= clear_accum_pending;
            read_valid_d      <= read_issue;

            if (start_fire && !busy) begin
                busy      <= 1'b1;
                done      <= 1'b0;
                run_count <= '0;
                k_count   <= '0;
                if (OPERAND_BUFFERS == 2) begin
                    active_a_bank <= start_bank_a_sel;
                    active_b_bank <= start_bank_b_sel;
                end else begin
                    active_a_bank <= 1'b0;
                    active_b_bank <= 1'b0;
                end
                if (start_clear_accum)
                    clear_accum_pending <= 1'b1;
            end else if (busy) begin
                run_count <= run_count + RUN_W'(1);
                if (read_issue)
                    k_count <= k_count + K_W'(1);
                if (run_count == RUN_W'(RUN_CYCLES-1)) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                end
            end
        end
    end

    generate
        genvar gb, gr;
        for (gb = 0; gb < OPERAND_BUFFERS; gb++) begin : G_A_BANK
            for (gr = 0; gr < PE_ROWS; gr++) begin : G_A_ROW
                localparam int BANK_IDX = gb;
                localparam int ROW_IDX  = gr;
                (* ram_style = "block" *) logic signed [15:0] a_mem [0:PE_K-1];
                logic signed [15:0] a_q;

                always_ff @(posedge clk) begin
                    if (load_fire && !busy && (load_operand_sel == 2'b00) && (load_addr < ADDR_W'(PE_K)) &&
                        ((OPERAND_BUFFERS == 1) || (load_bank_sel == BANK_IDX[0]))) begin
                        if ((ROW_IDX < LANES_PER_LOAD_BEAT) && (load_group_idx == 1'b0)) begin
                            a_mem[load_addr] <= $signed(load_data[16*ROW_IDX +: 16]);
                        end else if ((ROW_IDX >= LANES_PER_LOAD_BEAT) &&
                                     (ROW_IDX < (2*LANES_PER_LOAD_BEAT)) &&
                                     (load_group_idx == 1'b1)) begin
                            a_mem[load_addr] <= $signed(load_data[16*(ROW_IDX-LANES_PER_LOAD_BEAT) +: 16]);
                        end
                    end else if (read_issue && ((OPERAND_BUFFERS == 1) || (active_a_bank == BANK_IDX[0]))) begin
                        a_q <= a_mem[k_count];
                    end
                end

                assign a_rd_data[gb][gr] = a_q;
            end
        end

        genvar gc;
        for (gb = 0; gb < OPERAND_BUFFERS; gb++) begin : G_B_BANK
            for (gc = 0; gc < PE_COLS; gc++) begin : G_B_COL
                localparam int BANK_IDX = gb;
                localparam int COL_IDX  = gc;
                (* ram_style = "block" *) logic signed [15:0] b_mem [0:PE_K-1];
                logic signed [15:0] b_q;

                always_ff @(posedge clk) begin
                    if (load_fire && !busy && (load_operand_sel == 2'b01) && (load_addr < ADDR_W'(PE_K)) &&
                        ((OPERAND_BUFFERS == 1) || (load_bank_sel == BANK_IDX[0]))) begin
                        if ((COL_IDX < LANES_PER_LOAD_BEAT) && (load_group_idx == 1'b0)) begin
                            b_mem[load_addr] <= $signed(load_data[16*COL_IDX +: 16]);
                        end else if ((COL_IDX >= LANES_PER_LOAD_BEAT) &&
                                     (COL_IDX < (2*LANES_PER_LOAD_BEAT)) &&
                                     (load_group_idx == 1'b1)) begin
                            b_mem[load_addr] <= $signed(load_data[16*(COL_IDX-LANES_PER_LOAD_BEAT) +: 16]);
                        end
                    end else if (read_issue && ((OPERAND_BUFFERS == 1) || (active_b_bank == BANK_IDX[0]))) begin
                        b_q <= b_mem[k_count];
                    end
                end

                assign b_rd_data[gb][gc] = b_q;
            end
        end
    endgenerate

    generate
        for (gr = 0; gr < PE_ROWS; gr++) begin : G_A_BOUNDARY
            logic signed [15:0] selected;
            if (OPERAND_BUFFERS == 1) begin
                assign selected = a_rd_data[0][gr];
            end else begin
                assign selected = active_a_bank ? a_rd_data[1][gr] : a_rd_data[0][gr];
            end
            // Match the valid wave at PE (r,c), which arrives at k+r+c.
            // The PE valid chain discards all stale data before that wave.
            if (gr == 0) begin
                assign a_boundary[gr] = selected;
            end else begin : G_SKEW
                logic signed [15:0] delay_q [0:gr-1];
                always_ff @(posedge clk) begin
                    delay_q[0] <= selected;
                    for (int d=1; d<gr; d++)
                        delay_q[d] <= delay_q[d-1];
                end
                assign a_boundary[gr] = delay_q[gr-1];
            end
        end
        for (gc = 0; gc < PE_COLS; gc++) begin : G_B_BOUNDARY
            logic signed [15:0] selected;
            if (OPERAND_BUFFERS == 1) begin
                assign selected = b_rd_data[0][gc];
            end else begin
                assign selected = active_b_bank ? b_rd_data[1][gc] : b_rd_data[0][gc];
            end
            // Match the valid wave at PE (r,c), which arrives at k+r+c.
            // The PE valid chain discards all stale data before that wave.
            if (gc == 0) begin
                assign b_boundary[gc] = selected;
            end else begin : G_SKEW
                logic signed [15:0] delay_q [0:gc-1];
                always_ff @(posedge clk) begin
                    delay_q[0] <= selected;
                    for (int d=1; d<gc; d++)
                        delay_q[d] <= delay_q[d-1];
                end
                assign b_boundary[gc] = delay_q[gc-1];
            end
        end
    endgenerate

    generate
        genvar r, c;
        for (r = 0; r < PE_ROWS; r++) begin : G_ROW
            for (c = 0; c < PE_COLS; c++) begin : G_COL
                logic signed [15:0] a_in_w;
                logic signed [15:0] b_in_w;
                logic v_in_w;

                if (c == 0) begin
                    assign a_in_w = a_boundary[r];
                end else begin
                    assign a_in_w = a_fwd[r][c-1];
                end

                if (r == 0) begin
                    assign b_in_w = b_boundary[c];
                end else begin
                    assign b_in_w = b_fwd[r-1][c];
                end

                if ((r == 0) && (c == 0)) begin
                    assign v_in_w = read_valid_d;
                end else if (c == 0) begin
                    assign v_in_w = v_fwd[r-1][0];
                end else begin
                    assign v_in_w = v_fwd[r][c-1];
                end

                gemm_pe #(
                    .ACC_W(ACC_W)
                ) u_pe (
                    .clk(clk),
                    .rst(rst),
                    .clear_accum(clear_accum_pulse),
                    .valid_in(v_in_w),
                    .a_in(a_in_w),
                    .b_in(b_in_w),
                    .a_out(a_fwd[r][c]),
                    .b_out(b_fwd[r][c]),
                    .valid_out(v_fwd[r][c]),
                    .acc_out(acc_mat[r][c])
                );
            end
        end
    endgenerate

    generate
        genvar tr, tc;
        for (tr = 0; tr < ROW_TILES; tr++) begin : G_LEAF_ROW
            for (tc = 0; tc < COL_TILES; tc++) begin : G_LEAF_COL
                localparam int RB = tr * TILE_ROWS;
                localparam int CB = tc * TILE_COLS;
                logic signed [ACC_W-1:0] leaf_sel_c;
                logic leaf_hit_c;
                integer lr;
                integer lc;

                always_comb begin
                    leaf_sel_c = '0;
                    leaf_hit_c = 1'b0;
                    for (lr = 0; lr < TILE_ROWS; lr++) begin
                        for (lc = 0; lc < TILE_COLS; lc++) begin
                            if (((RB + lr) < PE_ROWS) &&
                                ((CB + lc) < PE_COLS) &&
                                (rd_row_q == ROW_W'(RB + lr)) &&
                                (rd_col_q == COL_W'(CB + lc))) begin
                                leaf_hit_c = 1'b1;
                                leaf_sel_c = acc_mat[RB + lr][CB + lc];
                            end
                        end
                    end
                end

                always_ff @(posedge clk) begin
                    leaf_data[tr][tc] <= leaf_sel_c;
                    leaf_hit[tr][tc]  <= req_v_q && leaf_hit_c;
                end

                assign col_data[tr][0][tc] = leaf_data[tr][tc];
                assign col_hit[tr][0][tc]  = leaf_hit[tr][tc];
            end
        end
    endgenerate

    generate
        genvar cs, rt, cn;
        for (cs = 0; cs < COL_STAGES; cs++) begin : G_COL_MERGE_STAGE
            localparam int IN_N  = reduce_nodes(COL_TILES, cs);
            localparam int OUT_N = reduce_nodes(COL_TILES, cs+1);
            for (rt = 0; rt < ROW_TILES; rt++) begin : G_COL_MERGE_ROW
                for (cn = 0; cn < OUT_N; cn++) begin : G_COL_MERGE_NODE
                    localparam int L_IDX = 2*cn;
                    localparam int R_IDX = 2*cn + 1;
                    always_ff @(posedge clk) begin
                        if (R_IDX < IN_N) begin
                            col_hit[rt][cs+1][cn] <= col_hit[rt][cs][L_IDX] | col_hit[rt][cs][R_IDX];
                            col_data[rt][cs+1][cn] <= col_hit[rt][cs][R_IDX] ? col_data[rt][cs][R_IDX]
                                                                               : col_data[rt][cs][L_IDX];
                        end else begin
                            col_hit[rt][cs+1][cn]  <= col_hit[rt][cs][L_IDX];
                            col_data[rt][cs+1][cn] <= col_data[rt][cs][L_IDX];
                        end
                    end
                end
            end
        end
    endgenerate

    generate
        for (tr = 0; tr < ROW_TILES; tr++) begin : G_ROW_STAGE0
            assign row_data[0][tr] = col_data[tr][COL_STAGES][0];
            assign row_hit[0][tr]  = col_hit[tr][COL_STAGES][0];
        end
    endgenerate

    generate
        genvar rs, rn;
        for (rs = 0; rs < ROW_STAGES; rs++) begin : G_ROW_MERGE_STAGE
            localparam int IN_N  = reduce_nodes(ROW_TILES, rs);
            localparam int OUT_N = reduce_nodes(ROW_TILES, rs+1);
            for (rn = 0; rn < OUT_N; rn++) begin : G_ROW_MERGE_NODE
                localparam int U_IDX = 2*rn;
                localparam int D_IDX = 2*rn + 1;
                always_ff @(posedge clk) begin
                    if (D_IDX < IN_N) begin
                        row_hit[rs+1][rn] <= row_hit[rs][U_IDX] | row_hit[rs][D_IDX];
                        row_data[rs+1][rn] <= row_hit[rs][D_IDX] ? row_data[rs][D_IDX]
                                                                   : row_data[rs][U_IDX];
                    end else begin
                        row_hit[rs+1][rn]  <= row_hit[rs][U_IDX];
                        row_data[rs+1][rn] <= row_data[rs][U_IDX];
                    end
                end
            end
        end
    endgenerate

    integer v;
    always_ff @(posedge clk) begin
        if (rst) begin
            req_v_q      <= 1'b0;
            rd_row_q     <= '0;
            rd_col_q     <= '0;
            valid_pipe   <= '0;
            result_valid <= 1'b0;
            result_data  <= '0;
        end else begin
            req_v_q <= result_rd_en;
            if (result_rd_en) begin
                rd_row_q <= result_row;
                rd_col_q <= result_col;
            end

            valid_pipe[0] <= result_rd_en;
            for (v = 1; v < READ_LATENCY; v++) begin
                valid_pipe[v] <= valid_pipe[v-1];
            end

            result_valid <= valid_pipe[READ_LATENCY-1];
            if (valid_pipe[READ_LATENCY-1]) begin
                if (row_hit[ROW_STAGES][0])
                    result_data <= row_data[ROW_STAGES][0];
                else
                    result_data <= '0;
            end
        end
    end

endmodule
