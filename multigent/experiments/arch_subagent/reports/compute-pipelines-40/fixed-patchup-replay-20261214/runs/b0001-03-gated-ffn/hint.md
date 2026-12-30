Replace the first-stage register drawing from 512 accumulators with a column-local gather of at most 32 raw words into each register, then choose the column from registered words. Preserve the prior snapshot, valid and coordinate staging, and held response. Use the supplied unconditional temporary row payload capture and unchanged PE, operand and compute logic. The failed 4x4 tree used 12,288 MUXF8 and some column controls had 49,152 sinks.
Use the exact previously routed implementation below as a reference. Emit complete changed modules. A byte-identical reproduction is acceptable.

ROUTED REFERENCE gemm_engine.sv
module gemm_engine #(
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
        end else begin
            done_pulse  <= 1'b0;
            clear_pulse <= 1'b0;

            // Read stage 0: capture request metadata
            read_stage0_v <= read_req;
            if (read_req) begin
                read_row_q0 <= read_row;
                read_col_q0 <= read_col;
            end

            // Read stage 1: capture selected row metadata
            read_stage1_v <= read_stage0_v;
            if (read_stage0_v) begin
                read_col_q1 <= read_col_q0;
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

    always_ff @(posedge clk) begin : READ_ROW_CAPTURE
        for (int ccap = 0; ccap < GEMM_COLS; ccap++) begin
            read_row_reg[ccap] <= read_row_comb[ccap];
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

                gemm_pe #(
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

    result_selector #(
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

ROUTED REFERENCE result_selector.sv
module result_selector #(
    parameter int GEMM_ROWS = 32,
    parameter int GEMM_COLS = 64,
    parameter int ACC_W     = 48
) (
    input  logic                                       clk,
    input  logic                                       rst,
    input  logic                                       req_valid,
    input  logic [$clog2(GEMM_ROWS)-1:0]              req_row,
    input  logic [$clog2(GEMM_COLS)-1:0]              req_col,
    input  logic signed [GEMM_ROWS*GEMM_COLS*ACC_W-1:0] acc_matrix_flat,
    output logic                                       rsp_valid,
    output logic signed [ACC_W-1:0]                   rsp_data
);

    localparam int ROW_W = $clog2(GEMM_ROWS);
    localparam int COL_W = $clog2(GEMM_COLS);
    localparam int ROW_SLICE_W = GEMM_COLS * ACC_W;

    logic v0, v1, v2;

    logic [ROW_W-1:0] row_s0;
    logic [COL_W-1:0] col_s0;
    logic [COL_W-1:0] col_s1;

    logic signed [ROW_SLICE_W-1:0] row_slice_comb;
    logic signed [ROW_SLICE_W-1:0] row_slice_s1;
    logic signed [ACC_W-1:0]       col_sel_comb;
    logic signed [ACC_W-1:0]       rsp_data_q;

    always_comb begin
        row_slice_comb = '0;
        for (int rr = 0; rr < GEMM_ROWS; rr++) begin
            if (row_s0 == ROW_W'(rr)) begin
                row_slice_comb = acc_matrix_flat[(rr*ROW_SLICE_W) +: ROW_SLICE_W];
            end
        end

        col_sel_comb = '0;
        for (int cc = 0; cc < GEMM_COLS; cc++) begin
            if (col_s1 == COL_W'(cc)) begin
                col_sel_comb = row_slice_s1[(cc*ACC_W) +: ACC_W];
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            v0         <= 1'b0;
            v1         <= 1'b0;
            v2         <= 1'b0;
            row_s0     <= '0;
            col_s0     <= '0;
            col_s1     <= '0;
            row_slice_s1 <= '0;
            rsp_data_q <= '0;
        end else begin
            v0 <= req_valid;
            if (req_valid) begin
                row_s0 <= req_row;
                col_s0 <= req_col;
            end

            v1 <= v0;
            if (v0) begin
                row_slice_s1 <= row_slice_comb;
                col_s1 <= col_s0;
            end

            v2 <= v1;
            if (v1) begin
                rsp_data_q <= col_sel_comb;
            end
        end
    end

    assign rsp_valid = v2;
    assign rsp_data  = rsp_data_q;

endmodule
