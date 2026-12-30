module gemm_engine #(
    parameter int ROWS              = 40,
    parameter int COLS              = 56,
    parameter int K                 = 96,
    parameter int LANES_PER_LOAD    = 32,
    parameter int A_BANKS           = 1,
    parameter int B_BANKS           = 1,
    parameter int READ_RESP_LATENCY = 2
) (
    input  logic               clk,
    input  logic               rst,

    input  logic               ld_valid,
    input  logic [1:0]         ld_operand_sel,
    input  logic [5:0]         ld_group_idx,
    input  logic [11:0]        ld_k_addr,
    input  logic [511:0]       ld_data_512,

    input  logic               start_pulse,
    input  logic               clear_accum,
    input  logic               a_bank_sel,
    input  logic               b_bank_sel,

    output logic               busy,
    output logic               done,
    output logic               illegal_cmd,

    input  logic               rd_req_valid,
    output logic               rd_req_ready,
    input  logic [5:0]         rd_req_row,
    input  logic [5:0]         rd_req_col,
    output logic               rd_rsp_valid,
    input  logic               rd_rsp_ready,
    output logic [63:0]        rd_rsp_data
);

    localparam int STEP_MAX = K + ROWS + COLS - 2;
    localparam int STEP_W   = (STEP_MAX + 2 <= 1) ? 1 : $clog2(STEP_MAX + 2);
    localparam int KTMR_W   = (READ_RESP_LATENCY + 1 <= 1) ? 1 : $clog2(READ_RESP_LATENCY + 1);

    localparam int ROW_GROUP_SIZE = 8;
    localparam int COL_GROUP_SIZE = 8;
    localparam int ROW_GROUPS     = (ROWS + ROW_GROUP_SIZE - 1) / ROW_GROUP_SIZE;
    localparam int COL_GROUPS     = (COLS + COL_GROUP_SIZE - 1) / COL_GROUP_SIZE;
    localparam int TOTAL_GROUPS   = ROW_GROUPS * COL_GROUPS;

    logic [STEP_W-1:0] step_ctr;
    logic clear_on_start;
    logic active_a_bank;
    logic active_b_bank;

    logic signed [15:0] a_bank_rd [0:A_BANKS-1][0:ROWS-1];
    logic signed [15:0] b_bank_rd [0:B_BANKS-1][0:COLS-1];

    logic [11:0] a_rd_addr [0:ROWS-1];
    logic [11:0] b_rd_addr [0:COLS-1];

    logic signed [15:0] a_feed [0:ROWS-1];
    logic signed [15:0] b_feed [0:COLS-1];

    logic pe_en;
    logic pe_clr;

    logic signed [15:0] a_fwd [0:ROWS-1][0:COLS-1];
    logic signed [15:0] b_fwd [0:ROWS-1][0:COLS-1];
    logic signed [47:0] acc_mat [0:ROWS-1][0:COLS-1];

    logic rd_timer_active;
    logic [KTMR_W-1:0] rd_timer;

    logic signed [47:0] local_group_sel_comb [0:TOTAL_GROUPS-1];
    logic               local_group_hit_comb [0:TOTAL_GROUPS-1];
    logic signed [47:0] local_group_sel_reg  [0:TOTAL_GROUPS-1];
    logic               local_group_hit_reg  [0:TOTAL_GROUPS-1];
    logic               local_stage_valid;

    logic signed [47:0] global_group_selected;

    integer r, c;
    integer g;

    always_comb begin
        for (r = 0; r < ROWS; r++) begin
            a_rd_addr[r] = 12'd0;
            if (busy && (step_ctr < STEP_MAX) && (step_ctr >= r) && ((step_ctr - r) < K)) begin
                a_rd_addr[r] = step_ctr - r;
            end
        end
        for (c = 0; c < COLS; c++) begin
            b_rd_addr[c] = 12'd0;
            if (busy && (step_ctr < STEP_MAX) && (step_ctr >= c) && ((step_ctr - c) < K)) begin
                b_rd_addr[c] = step_ctr - c;
            end
        end
    end

    always_comb begin
        for (r = 0; r < ROWS; r++) begin
            a_feed[r] = '0;
            if (step_ctr > 0) begin
                if (((step_ctr - 1) >= r) && (((step_ctr - 1) - r) < K)) begin
                    a_feed[r] = a_bank_rd[active_a_bank][r];
                end
            end
        end
        for (c = 0; c < COLS; c++) begin
            b_feed[c] = '0;
            if (step_ctr > 0) begin
                if (((step_ctr - 1) >= c) && (((step_ctr - 1) - c) < K)) begin
                    b_feed[c] = b_bank_rd[active_b_bank][c];
                end
            end
        end
    end

    assign pe_en  = busy;
    assign pe_clr = busy && (step_ctr == 0) && clear_on_start;

    genvar ga_b, ga_r;
    generate
        for (ga_b = 0; ga_b < A_BANKS; ga_b++) begin : g_a_bank
            for (ga_r = 0; ga_r < ROWS; ga_r++) begin : g_a_row
                (* ram_style = "block" *) logic signed [15:0] a_mem [0:K-1];
                localparam int LANE_A = ga_r % LANES_PER_LOAD;
                localparam int GROUP_A = ga_r / LANES_PER_LOAD;

                always_ff @(posedge clk) begin
                    if (!rst) begin
                        if (ld_valid && !busy && (ld_operand_sel == 2'b00) && (ld_k_addr < K) && (ga_b == a_bank_sel)) begin
                            if (ld_group_idx == GROUP_A[5:0]) begin
                                a_mem[ld_k_addr] <= $signed(ld_data_512[(16*LANE_A) +: 16]);
                            end
                        end
                        if (busy && (step_ctr < STEP_MAX) && (ga_b == active_a_bank)) begin
                            a_bank_rd[ga_b][ga_r] <= a_mem[a_rd_addr[ga_r]];
                        end
                    end
                end
            end
        end

        genvar gb_b, gb_c;
        for (gb_b = 0; gb_b < B_BANKS; gb_b++) begin : g_b_bank
            for (gb_c = 0; gb_c < COLS; gb_c++) begin : g_b_col
                (* ram_style = "block" *) logic signed [15:0] b_mem [0:K-1];
                localparam int LANE_B = gb_c % LANES_PER_LOAD;
                localparam int GROUP_B = gb_c / LANES_PER_LOAD;

                always_ff @(posedge clk) begin
                    if (!rst) begin
                        if (ld_valid && !busy && (ld_operand_sel == 2'b01) && (ld_k_addr < K) && (gb_b == b_bank_sel)) begin
                            if (ld_group_idx == GROUP_B[5:0]) begin
                                b_mem[ld_k_addr] <= $signed(ld_data_512[(16*LANE_B) +: 16]);
                            end
                        end
                        if (busy && (step_ctr < STEP_MAX) && (gb_b == active_b_bank)) begin
                            b_bank_rd[gb_b][gb_c] <= b_mem[b_rd_addr[gb_c]];
                        end
                    end
                end
            end
        end
    endgenerate

    genvar pr, pc;
    generate
        for (pr = 0; pr < ROWS; pr++) begin : g_pe_r
            for (pc = 0; pc < COLS; pc++) begin : g_pe_c
                logic signed [15:0] a_in_l;
                logic signed [15:0] b_in_l;

                if (pc == 0) begin
                    always_comb a_in_l = a_feed[pr];
                end else begin
                    always_comb a_in_l = a_fwd[pr][pc-1];
                end

                if (pr == 0) begin
                    always_comb b_in_l = b_feed[pc];
                end else begin
                    always_comb b_in_l = b_fwd[pr-1][pc];
                end

                gemm_pe u_pe (
                    .clk(clk),
                    .rst(rst),
                    .en(pe_en),
                    .clr(pe_clr),
                    .a_in(a_in_l),
                    .b_in(b_in_l),
                    .a_out(a_fwd[pr][pc]),
                    .b_out(b_fwd[pr][pc]),
                    .acc_out(acc_mat[pr][pc])
                );
            end
        end
    endgenerate

    always_comb begin
        for (g = 0; g < TOTAL_GROUPS; g++) begin
            local_group_hit_comb[g] = 1'b0;
            local_group_sel_comb[g] = '0;
        end

        for (int rg = 0; rg < ROW_GROUPS; rg++) begin
            for (int cg = 0; cg < COL_GROUPS; cg++) begin
                int group_idx;
                group_idx = (rg * COL_GROUPS) + cg;
                for (int rr = 0; rr < ROW_GROUP_SIZE; rr++) begin
                    for (int cc = 0; cc < COL_GROUP_SIZE; cc++) begin
                        if (((rg*ROW_GROUP_SIZE + rr) < ROWS) &&
                            ((cg*COL_GROUP_SIZE + cc) < COLS) &&
                            (rd_req_row == (rg*ROW_GROUP_SIZE + rr)) &&
                            (rd_req_col == (cg*COL_GROUP_SIZE + cc))) begin
                            local_group_hit_comb[group_idx] = 1'b1;
                            local_group_sel_comb[group_idx] = acc_mat[rg*ROW_GROUP_SIZE + rr][cg*COL_GROUP_SIZE + cc];
                        end
                    end
                end
            end
        end
    end

    always_comb begin
        global_group_selected = '0;
        for (g = 0; g < TOTAL_GROUPS; g++) begin
            if (local_group_hit_reg[g]) begin
                global_group_selected = local_group_sel_reg[g];
            end
        end
    end

    assign rd_req_ready = done && !busy && !rd_timer_active && !rd_rsp_valid;

    always_ff @(posedge clk) begin
        illegal_cmd <= 1'b0;

        if (rst) begin
            busy            <= 1'b0;
            done            <= 1'b0;
            step_ctr        <= '0;
            clear_on_start  <= 1'b0;
            active_a_bank   <= 1'b0;
            active_b_bank   <= 1'b0;
            rd_timer_active <= 1'b0;
            rd_timer        <= '0;
            rd_rsp_valid    <= 1'b0;
            rd_rsp_data     <= 64'd0;
            local_stage_valid <= 1'b0;
            for (g = 0; g < TOTAL_GROUPS; g++) begin
                local_group_hit_reg[g] <= 1'b0;
                local_group_sel_reg[g] <= '0;
            end
        end else begin
            if (ld_valid) begin
                if (busy || (ld_k_addr >= K) || ((ld_operand_sel != 2'b00) && (ld_operand_sel != 2'b01))) begin
                    illegal_cmd <= 1'b1;
                end
            end

            if (start_pulse) begin
                if (busy) begin
                    illegal_cmd <= 1'b1;
                end else begin
                    busy           <= 1'b1;
                    done           <= 1'b0;
                    step_ctr       <= '0;
                    clear_on_start <= clear_accum;
                    active_a_bank  <= a_bank_sel;
                    active_b_bank  <= b_bank_sel;
                end
            end

            if (busy) begin
                if (step_ctr == STEP_MAX[STEP_W-1:0]) begin
                    busy     <= 1'b0;
                    done     <= 1'b1;
                    step_ctr <= '0;
                end else begin
                    step_ctr <= step_ctr + 1'b1;
                end
            end

            if (rd_req_valid && rd_req_ready) begin
                if ((rd_req_row >= ROWS) || (rd_req_col >= COLS)) begin
                    illegal_cmd <= 1'b1;
                end else begin
                    for (g = 0; g < TOTAL_GROUPS; g++) begin
                        local_group_hit_reg[g] <= local_group_hit_comb[g];
                        local_group_sel_reg[g] <= local_group_sel_comb[g];
                    end
                    local_stage_valid <= 1'b1;
                    rd_timer_active   <= 1'b1;
                    rd_timer          <= READ_RESP_LATENCY[KTMR_W-1:0];
                end
            end else if (rd_req_valid && !rd_req_ready) begin
                illegal_cmd <= 1'b1;
            end

            if (local_stage_valid) begin
                rd_rsp_data       <= {{16{global_group_selected[47]}}, global_group_selected};
                local_stage_valid <= 1'b0;
            end

            if (rd_timer_active) begin
                if (rd_timer != 0) begin
                    rd_timer <= rd_timer - 1'b1;
                end
                if (rd_timer == 1) begin
                    rd_rsp_valid    <= 1'b1;
                    rd_timer_active <= 1'b0;
                end
            end

            if (rd_rsp_valid && rd_rsp_ready) begin
                rd_rsp_valid <= 1'b0;
            end
        end
    end

endmodule
