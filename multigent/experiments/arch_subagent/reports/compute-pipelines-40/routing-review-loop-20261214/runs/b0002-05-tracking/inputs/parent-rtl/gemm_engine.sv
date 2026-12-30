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
    localparam int ROW_W      = (PE_ROWS>1)?$clog2(PE_ROWS):1;
    localparam int COL_W      = (PE_COLS>1)?$clog2(PE_COLS):1;
    localparam int K_W        = (PE_K>1)?$clog2(PE_K+1):1;
    localparam int ADDR_W     = (MAX_K_SUPPORTED>1)?$clog2(MAX_K_SUPPORTED):1;
    localparam int RUN_CYCLES = PE_K + PE_ROWS + PE_COLS + MAC_PIPE_STAGES + 2;
    localparam int RUN_W      = (RUN_CYCLES>1)?$clog2(RUN_CYCLES+1):1;

    localparam int COL_GROUPS      = (PE_COLS >= 4) ? 4 : PE_COLS;
    localparam int ROW_GROUPS      = (PE_ROWS >= 4) ? 4 : PE_ROWS;
    localparam int COLS_PER_GROUP  = (PE_COLS + COL_GROUPS - 1) / COL_GROUPS;
    localparam int ROWS_PER_GROUP  = (PE_ROWS + ROW_GROUPS - 1) / ROW_GROUPS;

    logic [RUN_W-1:0] run_count;
    logic [K_W-1:0]   k_count;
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

    assign read_issue = busy && (k_count < K_W'(PE_K));

    always_ff @(posedge clk) begin
        if (rst) begin
            busy              <= 1'b0;
            done              <= 1'b0;
            run_count         <= '0;
            k_count           <= '0;
            clear_accum_pulse <= 1'b0;
            active_a_bank     <= 1'b0;
            active_b_bank     <= 1'b0;
            read_valid_d      <= 1'b0;
        end else begin
            clear_accum_pulse <= 1'b0;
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
                    clear_accum_pulse <= 1'b1;
            end else if (busy) begin
                run_count <= run_count + RUN_W'(1);
                if (k_count < K_W'(PE_K))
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
            if (OPERAND_BUFFERS == 1) begin
                assign a_boundary[gr] = a_rd_data[0][gr];
            end else begin
                assign a_boundary[gr] = active_a_bank ? a_rd_data[1][gr] : a_rd_data[0][gr];
            end
        end
        for (gc = 0; gc < PE_COLS; gc++) begin : G_B_BOUNDARY
            if (OPERAND_BUFFERS == 1) begin
                assign b_boundary[gc] = b_rd_data[0][gc];
            end else begin
                assign b_boundary[gc] = active_b_bank ? b_rd_data[1][gc] : b_rd_data[0][gc];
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

    logic rd0_valid, rd1_valid;
    logic [ROW_W-1:0] rd0_row;
    logic [COL_W-1:0] rd0_col;
    logic signed [ACC_W-1:0] rd1_data;
    logic signed [ACC_W-1:0] selected_acc;

    logic [COL_GROUPS-1:0] col_group_hit;
    logic [ROW_GROUPS-1:0] row_group_hit;
    logic signed [ACC_W-1:0] col_group_pick [0:PE_ROWS-1][0:COL_GROUPS-1];
    logic signed [ACC_W-1:0] col_pick_per_row [0:PE_ROWS-1];
    logic signed [ACC_W-1:0] row_group_pick [0:ROW_GROUPS-1];

    integer rr, cc, rg, cg;

    always_comb begin
        for (cg = 0; cg < COL_GROUPS; cg++) begin
            col_group_hit[cg] = 1'b0;
            for (cc = 0; cc < COLS_PER_GROUP; cc++) begin
                if (((cg*COLS_PER_GROUP + cc) < PE_COLS) &&
                    (rd0_col == COL_W'(cg*COLS_PER_GROUP + cc)))
                    col_group_hit[cg] = 1'b1;
            end
        end
    end

    always_comb begin
        for (rg = 0; rg < ROW_GROUPS; rg++) begin
            row_group_hit[rg] = 1'b0;
            for (rr = 0; rr < ROWS_PER_GROUP; rr++) begin
                if (((rg*ROWS_PER_GROUP + rr) < PE_ROWS) &&
                    (rd0_row == ROW_W'(rg*ROWS_PER_GROUP + rr)))
                    row_group_hit[rg] = 1'b1;
            end
        end
    end

    always_comb begin
        for (rr = 0; rr < PE_ROWS; rr++) begin
            for (cg = 0; cg < COL_GROUPS; cg++) begin
                col_group_pick[rr][cg] = '0;
                for (cc = 0; cc < COLS_PER_GROUP; cc++) begin
                    if (((cg*COLS_PER_GROUP + cc) < PE_COLS) &&
                        (rd0_col == COL_W'(cg*COLS_PER_GROUP + cc)))
                        col_group_pick[rr][cg] = acc_mat[rr][cg*COLS_PER_GROUP + cc];
                end
            end
        end
    end

    always_comb begin
        for (rr = 0; rr < PE_ROWS; rr++) begin
            col_pick_per_row[rr] = '0;
            for (cg = 0; cg < COL_GROUPS; cg++) begin
                if (col_group_hit[cg])
                    col_pick_per_row[rr] = col_group_pick[rr][cg];
            end
        end
    end

    always_comb begin
        for (rg = 0; rg < ROW_GROUPS; rg++) begin
            row_group_pick[rg] = '0;
            for (rr = 0; rr < ROWS_PER_GROUP; rr++) begin
                if (((rg*ROWS_PER_GROUP + rr) < PE_ROWS) &&
                    (rd0_row == ROW_W'(rg*ROWS_PER_GROUP + rr)))
                    row_group_pick[rg] = col_pick_per_row[rg*ROWS_PER_GROUP + rr];
            end
        end
    end

    always_comb begin
        selected_acc = '0;
        for (rg = 0; rg < ROW_GROUPS; rg++) begin
            if (row_group_hit[rg])
                selected_acc = row_group_pick[rg];
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            rd0_valid    <= 1'b0;
            rd1_valid    <= 1'b0;
            result_valid <= 1'b0;
            rd0_row      <= '0;
            rd0_col      <= '0;
            rd1_data     <= '0;
            result_data  <= '0;
        end else begin
            rd0_valid <= result_rd_en;
            if (result_rd_en) begin
                rd0_row <= result_row;
                rd0_col <= result_col;
            end

            rd1_valid <= rd0_valid;
            if (rd0_valid)
                rd1_data <= selected_acc;

            result_valid <= rd1_valid;
            if (rd1_valid)
                result_data <= rd1_data;
        end
    end

endmodule
