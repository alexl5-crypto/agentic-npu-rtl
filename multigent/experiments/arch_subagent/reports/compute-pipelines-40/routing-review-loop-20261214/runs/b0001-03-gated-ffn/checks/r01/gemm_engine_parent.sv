module gemm_engine_parent #(
    parameter int GEMM_ROWS     = 32,
    parameter int GEMM_COLS     = 64,
    parameter int GEMM_K        = 64,
    parameter int OPERAND_BANKS = 1,
    parameter int ACC_W         = 48
) (
    input  logic                        clk,
    input  logic                        rst,
    input  logic                        load_valid,
    input  logic                        load_operand,
    input  logic [0:0]                  load_bank,
    input  logic                        load_group,
    input  logic [$clog2(GEMM_K)-1:0]   load_addr,
    input  logic [511:0]                load_data,
    input  logic                        start,
    input  logic                        clear_sum,
    output logic                        busy,
    output logic                        done_pulse,
    input  logic                        read_req,
    input  logic [$clog2(GEMM_ROWS)-1:0] read_row,
    input  logic [$clog2(GEMM_COLS)-1:0] read_col,
    output logic                        read_data_valid,
    output logic signed [ACC_W-1:0]     read_data,
    input  logic [0:0]                  start_bank_a,
    input  logic [0:0]                  start_bank_b
);

    localparam int BANK_W = 1;
    localparam int ADDR_W = $clog2(GEMM_K);
    localparam int KCNT_W = $clog2(GEMM_K+1);
    localparam int ROW_W  = $clog2(GEMM_ROWS);
    localparam int COL_W  = $clog2(GEMM_COLS);
    localparam int TOTAL_CYCLES = GEMM_K + GEMM_ROWS + GEMM_COLS - 1;
    localparam int RCNT_W = $clog2(TOTAL_CYCLES+1);

    logic [BANK_W-1:0] active_bank_a, active_bank_b;
    logic [KCNT_W-1:0] issue_k;
    logic [RCNT_W-1:0] run_count;
    logic              clear_pulse;
    logic              compute_issue;

    logic signed [15:0] a_rd [0:GEMM_ROWS-1][0:OPERAND_BANKS-1];
    logic signed [15:0] b_rd [0:GEMM_COLS-1][0:OPERAND_BANKS-1];

    logic signed [15:0] a_edge [0:GEMM_ROWS-1];
    logic signed [15:0] b_edge [0:GEMM_COLS-1];

    logic a_val [0:GEMM_ROWS-1][0:GEMM_COLS-1];
    logic b_val [0:GEMM_ROWS-1][0:GEMM_COLS-1];

    logic signed [15:0] a_link [0:GEMM_ROWS-1][0:GEMM_COLS-1];
    logic signed [15:0] b_link [0:GEMM_ROWS-1][0:GEMM_COLS-1];
    logic signed [ACC_W-1:0] pe_sum [0:GEMM_ROWS-1][0:GEMM_COLS-1];

    // Localized staged readout path
    logic                    read_stage0_v;
    logic                    read_stage1_v;
    logic [ROW_W-1:0]        read_row_q0;
    logic [COL_W-1:0]        read_col_q0;
    logic [COL_W-1:0]        read_col_q1;
    logic signed [ACC_W-1:0] read_row_comb [0:GEMM_COLS-1];
    logic signed [ACC_W-1:0] read_row_reg  [0:GEMM_COLS-1];
    logic signed [GEMM_ROWS*GEMM_COLS*ACC_W-1:0] read_matrix_flat;

    integer r, c;

    assign compute_issue = busy && (issue_k < KCNT_W'(GEMM_K));

    always_ff @(posedge clk) begin
        if (rst) begin
            busy          <= 1'b0;
            done_pulse    <= 1'b0;
            issue_k       <= '0;
            run_count     <= '0;
            active_bank_a <= '0;
            active_bank_b <= '0;
            clear_pulse   <= 1'b0;
            read_stage0_v <= 1'b0;
            read_stage1_v <= 1'b0;
            read_row_q0   <= '0;
            read_col_q0   <= '0;
            read_col_q1   <= '0;
            for (r = 0; r < GEMM_ROWS; r++) begin
                for (c = 0; c < GEMM_COLS; c++) begin
                    a_val[r][c] <= 1'b0;
                    b_val[r][c] <= 1'b0;
                end
            end
            for (c = 0; c < GEMM_COLS; c++) begin
                read_row_reg[c] <= '0;
            end
        end else begin
            done_pulse  <= 1'b0;
            clear_pulse <= 1'b0;

            // Read stage 0: capture request metadata
            read_stage0_v <= read_req;
            if (read_req) begin
                read_row_q0 <= read_row;
                read_col_q0 <= read_col;
            end

            // Read stage 1: capture selected row values
            read_stage1_v <= read_stage0_v;
            if (read_stage0_v) begin
                read_col_q1 <= read_col_q0;
                for (c = 0; c < GEMM_COLS; c++) begin
                    read_row_reg[c] <= read_row_comb[c];
                end
            end

            if (start && !busy) begin
                busy          <= 1'b1;
                issue_k       <= '0;
                run_count     <= '0;
                active_bank_a <= (OPERAND_BANKS <= 1) ? '0 : start_bank_a;
                active_bank_b <= (OPERAND_BANKS <= 1) ? '0 : start_bank_b;
                clear_pulse   <= clear_sum;
                for (r = 0; r < GEMM_ROWS; r++) begin
                    for (c = 0; c < GEMM_COLS; c++) begin
                        a_val[r][c] <= 1'b0;
                        b_val[r][c] <= 1'b0;
                    end
                end
            end else if (busy) begin
                run_count <= run_count + 1'b1;
                if (issue_k < KCNT_W'(GEMM_K)) issue_k <= issue_k + 1'b1;

                for (r = 0; r < GEMM_ROWS; r++) begin
                    for (c = 0; c < GEMM_COLS; c++) begin
                        if (c == 0) a_val[r][c] <= compute_issue;
                        else        a_val[r][c] <= a_val[r][c-1];

                        if (r == 0) b_val[r][c] <= compute_issue;
                        else        b_val[r][c] <= b_val[r-1][c];
                    end
                end

                if (run_count == RCNT_W'(TOTAL_CYCLES-1)) begin
                    busy      <= 1'b0;
                    done_pulse <= 1'b1;
                end
            end
        end
    end

    always_comb begin
        for (int rr = 0; rr < GEMM_ROWS; rr++) begin
            a_edge[rr] = '0;
            for (int bb = 0; bb < OPERAND_BANKS; bb++) begin
                if (active_bank_a == BANK_W'(bb)) a_edge[rr] = a_rd[rr][bb];
            end
        end
        for (int cc = 0; cc < GEMM_COLS; cc++) begin
            b_edge[cc] = '0;
            for (int bb2 = 0; bb2 < OPERAND_BANKS; bb2++) begin
                if (active_bank_b == BANK_W'(bb2)) b_edge[cc] = b_rd[cc][bb2];
            end
        end
    end

    always_comb begin
        for (int cc = 0; cc < GEMM_COLS; cc++) begin
            read_row_comb[cc] = '0;
            for (int rr = 0; rr < GEMM_ROWS; rr++) begin
                if (read_row_q0 == ROW_W'(rr)) begin
                    read_row_comb[cc] = pe_sum[rr][cc];
                end
            end
        end

        read_matrix_flat = '0;
        for (int cc2 = 0; cc2 < GEMM_COLS; cc2++) begin
            read_matrix_flat[(cc2*ACC_W) +: ACC_W] = read_row_reg[cc2];
        end
    end

    genvar gr, gb;
    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : GEN_A_ROW
            for (gb = 0; gb < OPERAND_BANKS; gb++) begin : GEN_A_BANK
                (* ram_style = "block" *) logic signed [15:0] a_mem [0:GEMM_K-1];
                logic signed [15:0] a_rd_q;
                localparam int A_LSB = gr*16;

                always_ff @(posedge clk) begin
                    if (load_valid && !busy && (load_operand == 1'b0) && (load_group == 1'b0) &&
                        (load_bank == BANK_W'(gb)) && (KCNT_W'(load_addr) < KCNT_W'(GEMM_K))) begin
                        a_mem[load_addr] <= $signed(load_data[A_LSB +: 16]);
                    end
                    if (compute_issue && (active_bank_a == BANK_W'(gb))) begin
                        a_rd_q <= a_mem[issue_k[ADDR_W-1:0]];
                    end
                end

                assign a_rd[gr][gb] = a_rd_q;
            end
        end

        for (gr = 0; gr < GEMM_COLS; gr++) begin : GEN_B_COL
            localparam int B_GROUP = gr/32;
            localparam int B_LANE  = gr%32;
            localparam int B_LSB   = B_LANE*16;
            for (gb = 0; gb < OPERAND_BANKS; gb++) begin : GEN_B_BANK
                (* ram_style = "block" *) logic signed [15:0] b_mem [0:GEMM_K-1];
                logic signed [15:0] b_rd_q;

                always_ff @(posedge clk) begin
                    if (load_valid && !busy && (load_operand == 1'b1) &&
                        (load_group == B_GROUP[0]) &&
                        (load_bank == BANK_W'(gb)) && (KCNT_W'(load_addr) < KCNT_W'(GEMM_K))) begin
                        b_mem[load_addr] <= $signed(load_data[B_LSB +: 16]);
                    end
                    if (compute_issue && (active_bank_b == BANK_W'(gb))) begin
                        b_rd_q <= b_mem[issue_k[ADDR_W-1:0]];
                    end
                end

                assign b_rd[gr][gb] = b_rd_q;
            end
        end
    endgenerate

    genvar pr, pc;
    generate
        for (pr = 0; pr < GEMM_ROWS; pr++) begin : GEN_PE_ROW
            for (pc = 0; pc < GEMM_COLS; pc++) begin : GEN_PE_COL
                wire signed [15:0] pe_a_in = (pc == 0) ? a_edge[pr] : a_link[pr][pc-1];
                wire signed [15:0] pe_b_in = (pr == 0) ? b_edge[pc] : b_link[pr-1][pc];
                wire               pe_mac_en = busy && a_val[pr][pc] && b_val[pr][pc];

                gemm_pe_parent #(
                    .ACC_W(ACC_W)
                ) u_pe (
                    .clk(clk),
                    .rst(rst),
                    .a_in(pe_a_in),
                    .b_in(pe_b_in),
                    .a_out(a_link[pr][pc]),
                    .b_out(b_link[pr][pc]),
                    .mac_en(pe_mac_en),
                    .clear_sum(clear_pulse),
                    .sum_out(pe_sum[pr][pc])
                );
            end
        end
    endgenerate

    result_selector_parent #(
        .GEMM_ROWS(GEMM_ROWS),
        .GEMM_COLS(GEMM_COLS),
        .ACC_W(ACC_W)
    ) u_result_selector (
        .clk(clk),
        .rst(rst),
        .req_valid(read_stage1_v),
        .req_row('0),
        .req_col(read_col_q1),
        .acc_matrix_flat(read_matrix_flat),
        .rsp_valid(read_data_valid),
        .rsp_data(read_data)
    );

endmodule
