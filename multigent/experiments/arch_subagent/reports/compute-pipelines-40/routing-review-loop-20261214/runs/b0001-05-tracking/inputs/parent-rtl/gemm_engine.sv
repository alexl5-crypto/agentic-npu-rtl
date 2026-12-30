module gemm_engine #(
    parameter int GEMM_ROWS           = 48,
    parameter int GEMM_COLS           = 48,
    parameter int K_DEPTH             = 64,
    parameter int GEMM_OPERAND_BANKS  = 1,
    parameter int LOAD_LANES_PER_BEAT = 32,
    parameter int BANK_SEL_W          = 1,
    parameter int RESULT_RSP_LATENCY  = 2
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               start_pulse,
    input  logic               start_bank_sel,
    input  logic               sum_clear,
    output logic               busy,
    output logic               done,
    output logic               error_flag,
    input  logic               load_valid,
    output logic               load_ready,
    input  logic               load_operand_sel,
    input  logic               load_bank_sel,
    input  logic               load_group_idx,
    input  logic [5:0]         load_k_addr,
    input  logic [511:0]       load_data,
    input  logic               result_req_valid,
    output logic               result_req_ready,
    input  logic [5:0]         result_req_row,
    input  logic [5:0]         result_req_col,
    output logic               result_rsp_valid,
    input  logic               result_rsp_ready,
    output logic signed [63:0] result_rsp_data
);

    localparam int TOTAL_STEPS = K_DEPTH + GEMM_ROWS + GEMM_COLS;
    localparam int STEP_W      = (TOTAL_STEPS <= 1) ? 1 : $clog2(TOTAL_STEPS + 1);
    localparam int K_W         = (K_DEPTH <= 1) ? 1 : $clog2(K_DEPTH);

    logic busy_r, done_r, error_r;
    logic clear_phase;
    logic [STEP_W-1:0] step_counter;
    logic [STEP_W-1:0] issue_t;
    logic [STEP_W-1:0] issue_t_d;
    logic              issue_valid_d;
    logic              compute_bank_sel;

    logic [K_W-1:0] a_rd_addr [0:GEMM_ROWS-1];
    logic [K_W-1:0] b_rd_addr [0:GEMM_COLS-1];

    logic signed [15:0] a_rd_data [0:GEMM_ROWS-1][0:GEMM_OPERAND_BANKS-1];
    logic signed [15:0] b_rd_data [0:GEMM_COLS-1][0:GEMM_OPERAND_BANKS-1];

    logic signed [15:0] a_boundary [0:GEMM_ROWS-1];
    logic signed [15:0] b_boundary [0:GEMM_COLS-1];

    logic signed [15:0] a_mesh [0:GEMM_ROWS-1][0:GEMM_COLS];
    logic signed [15:0] b_mesh [0:GEMM_ROWS][0:GEMM_COLS-1];

    logic signed [47:0] c_accum [0:GEMM_ROWS-1][0:GEMM_COLS-1];

    logic acc_clear_pe;
    logic acc_en_pe;

    logic load_fire;
    logic bank_sel_legal_load;
    logic bank_sel_legal_start;

    logic row_legal;
    logic col_legal;

    logic [RESULT_RSP_LATENCY-1:0] rsp_pipe_valid;
    logic signed [63:0]            rsp_pipe_data [0:RESULT_RSP_LATENCY-1];
    logic                          rsp_pipe_stall;
    logic                          result_inflight;

    logic                          req_accept;
    logic signed [47:0]            req_selected_acc;
    logic signed [63:0]            req_selected_acc_ext;

    assign busy      = busy_r;
    assign done      = done_r;
    assign error_flag= error_r;

    assign load_ready = !busy_r;
    assign load_fire  = load_valid && load_ready;

    assign bank_sel_legal_load  = (GEMM_OPERAND_BANKS == 1) ? (load_bank_sel == 1'b0) : 1'b1;
    assign bank_sel_legal_start = (GEMM_OPERAND_BANKS == 1) ? (start_bank_sel == 1'b0) : 1'b1;

    assign row_legal = (result_req_row < GEMM_ROWS);
    assign col_legal = (result_req_col < GEMM_COLS);

    assign result_req_ready = done_r && !busy_r && !result_inflight && row_legal && col_legal;
    assign req_accept       = result_req_valid && result_req_ready;

    assign req_selected_acc     = c_accum[result_req_row][result_req_col];
    assign req_selected_acc_ext = {{16{req_selected_acc[47]}}, req_selected_acc};

    assign rsp_pipe_stall = rsp_pipe_valid[RESULT_RSP_LATENCY-1] && !result_rsp_ready;

    always_comb begin
        result_inflight = 1'b0;
        for (int i = 0; i < RESULT_RSP_LATENCY; i++) begin
            result_inflight = result_inflight | rsp_pipe_valid[i];
        end
    end

    assign result_rsp_valid = rsp_pipe_valid[RESULT_RSP_LATENCY-1];
    assign result_rsp_data  = rsp_pipe_data[RESULT_RSP_LATENCY-1];

    // Compute read address generation.
    always_comb begin
        for (int r = 0; r < GEMM_ROWS; r++) begin
            if ((issue_t >= r) && ((issue_t - r) < K_DEPTH)) begin
                a_rd_addr[r] = issue_t - r;
            end else begin
                a_rd_addr[r] = '0;
            end
        end
        for (int c = 0; c < GEMM_COLS; c++) begin
            if ((issue_t >= c) && ((issue_t - c) < K_DEPTH)) begin
                b_rd_addr[c] = issue_t - c;
            end else begin
                b_rd_addr[c] = '0;
            end
        end
    end

    // Boundary injection from selected banks.
    always_comb begin
        for (int r = 0; r < GEMM_ROWS; r++) begin
            if (issue_valid_d && (issue_t_d >= r) && ((issue_t_d - r) < K_DEPTH)) begin
                if (GEMM_OPERAND_BANKS == 1) begin
                    a_boundary[r] = a_rd_data[r][0];
                end else begin
                    a_boundary[r] = a_rd_data[r][compute_bank_sel];
                end
            end else begin
                a_boundary[r] = '0;
            end
        end

        for (int c = 0; c < GEMM_COLS; c++) begin
            if (issue_valid_d && (issue_t_d >= c) && ((issue_t_d - c) < K_DEPTH)) begin
                if (GEMM_OPERAND_BANKS == 1) begin
                    b_boundary[c] = b_rd_data[c][0];
                end else begin
                    b_boundary[c] = b_rd_data[c][compute_bank_sel];
                end
            end else begin
                b_boundary[c] = '0;
            end
        end
    end

    // Per-row A banks: each logical bank in its own generate scope + local sync process.
    genvar gr, gb;
    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_A_ROW
            for (gb = 0; gb < GEMM_OPERAND_BANKS; gb++) begin : G_A_BANK
                (* ram_style = "block" *) logic signed [15:0] a_mem [0:K_DEPTH-1];
                logic signed [15:0] a_rd_q;

                assign a_rd_data[gr][gb] = a_rd_q;

                if (gr < LOAD_LANES_PER_BEAT) begin : G_A_GRP0
                    always_ff @(posedge clk) begin
                        if (load_fire && !load_operand_sel && bank_sel_legal_load && (load_bank_sel == gb[0]) && (load_group_idx == 1'b0)) begin
                            a_mem[load_k_addr] <= load_data[(16*gr) +: 16];
                        end
                        a_rd_q <= a_mem[a_rd_addr[gr]];
                    end
                end else begin : G_A_GRP1
                    localparam int LANE1 = gr - LOAD_LANES_PER_BEAT;
                    always_ff @(posedge clk) begin
                        if (load_fire && !load_operand_sel && bank_sel_legal_load && (load_bank_sel == gb[0]) && (load_group_idx == 1'b1) && (LANE1 < LOAD_LANES_PER_BEAT)) begin
                            a_mem[load_k_addr] <= load_data[(16*LANE1) +: 16];
                        end
                        a_rd_q <= a_mem[a_rd_addr[gr]];
                    end
                end
            end
        end
    endgenerate

    // Per-column B banks: each logical bank in its own generate scope + local sync process.
    generate
        for (gr = 0; gr < GEMM_COLS; gr++) begin : G_B_COL
            for (gb = 0; gb < GEMM_OPERAND_BANKS; gb++) begin : G_B_BANK
                (* ram_style = "block" *) logic signed [15:0] b_mem [0:K_DEPTH-1];
                logic signed [15:0] b_rd_q;

                assign b_rd_data[gr][gb] = b_rd_q;

                if (gr < LOAD_LANES_PER_BEAT) begin : G_B_GRP0
                    always_ff @(posedge clk) begin
                        if (load_fire && load_operand_sel && bank_sel_legal_load && (load_bank_sel == gb[0]) && (load_group_idx == 1'b0)) begin
                            b_mem[load_k_addr] <= load_data[(16*gr) +: 16];
                        end
                        b_rd_q <= b_mem[b_rd_addr[gr]];
                    end
                end else begin : G_B_GRP1
                    localparam int LANE1 = gr - LOAD_LANES_PER_BEAT;
                    always_ff @(posedge clk) begin
                        if (load_fire && load_operand_sel && bank_sel_legal_load && (load_bank_sel == gb[0]) && (load_group_idx == 1'b1) && (LANE1 < LOAD_LANES_PER_BEAT)) begin
                            b_mem[load_k_addr] <= load_data[(16*LANE1) +: 16];
                        end
                        b_rd_q <= b_mem[b_rd_addr[gr]];
                    end
                end
            end
        end
    endgenerate

    // Systolic mesh wiring.
    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_A_BOUND
            assign a_mesh[gr][0] = a_boundary[gr];
        end
        for (gb = 0; gb < GEMM_COLS; gb++) begin : G_B_BOUND
            assign b_mesh[0][gb] = b_boundary[gb];
        end
    endgenerate

    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_PE_R
            for (gb = 0; gb < GEMM_COLS; gb++) begin : G_PE_C
                systolic_pe_int16 u_pe (
                    .clk(clk),
                    .rst(rst),
                    .acc_clear(acc_clear_pe),
                    .acc_en(acc_en_pe),
                    .a_in(a_mesh[gr][gb]),
                    .b_in(b_mesh[gr][gb]),
                    .a_out(a_mesh[gr][gb+1]),
                    .b_out(b_mesh[gr+1][gb]),
                    .acc_value(c_accum[gr][gb])
                );
            end
        end
    endgenerate

    assign acc_clear_pe = start_pulse && !busy_r && sum_clear && bank_sel_legal_start;
    assign acc_en_pe    = busy_r && !clear_phase;

    // Engine control / sticky error.
    always_ff @(posedge clk) begin
        if (rst) begin
            busy_r        <= 1'b0;
            done_r        <= 1'b0;
            error_r       <= 1'b0;
            clear_phase   <= 1'b0;
            step_counter  <= '0;
            issue_t       <= '0;
            issue_t_d     <= '0;
            issue_valid_d <= 1'b0;
            compute_bank_sel <= 1'b0;
        end else begin
            // Default delayed issue valid drop when idle.
            if (!busy_r) begin
                issue_valid_d <= 1'b0;
            end

            // Illegal timing/encoding checks.
            if (load_valid && busy_r) begin
                error_r <= 1'b1;
            end
            if (load_fire && !bank_sel_legal_load) begin
                error_r <= 1'b1;
            end

            if (start_pulse && busy_r) begin
                error_r <= 1'b1;
            end
            if (start_pulse && !sum_clear) begin
                error_r <= 1'b1;
            end
            if (start_pulse && !bank_sel_legal_start) begin
                error_r <= 1'b1;
            end

            if (result_req_valid) begin
                if (!done_r || busy_r || result_inflight || !row_legal || !col_legal) begin
                    error_r <= 1'b1;
                end
            end

            // Start accepted.
            if (start_pulse && !busy_r && sum_clear && bank_sel_legal_start) begin
                busy_r           <= 1'b1;
                done_r           <= 1'b0;
                clear_phase      <= 1'b1;
                step_counter     <= '0;
                issue_t          <= '0;
                issue_t_d        <= '0;
                issue_valid_d    <= 1'b0;
                compute_bank_sel <= start_bank_sel;
            end else if (busy_r) begin
                issue_t_d     <= issue_t;
                issue_valid_d <= !clear_phase;

                if (clear_phase) begin
                    clear_phase <= 1'b0;
                end else begin
                    if (step_counter == TOTAL_STEPS-1) begin
                        busy_r       <= 1'b0;
                        done_r       <= 1'b1;
                        issue_valid_d<= 1'b0;
                    end else begin
                        step_counter <= step_counter + 1'b1;
                        issue_t      <= issue_t + 1'b1;
                    end
                end
            end
        end
    end

    // Fixed-latency response pipeline; hold valid/data stable on output stall.
    always_ff @(posedge clk) begin
        if (rst) begin
            for (int i = 0; i < RESULT_RSP_LATENCY; i++) begin
                rsp_pipe_valid[i] <= 1'b0;
                rsp_pipe_data[i]  <= '0;
            end
        end else if (!rsp_pipe_stall) begin
            for (int i = RESULT_RSP_LATENCY-1; i > 0; i--) begin
                rsp_pipe_valid[i] <= rsp_pipe_valid[i-1];
                rsp_pipe_data[i]  <= rsp_pipe_data[i-1];
            end
            rsp_pipe_valid[0] <= req_accept;
            rsp_pipe_data[0]  <= req_selected_acc_ext;
        end
    end

endmodule
