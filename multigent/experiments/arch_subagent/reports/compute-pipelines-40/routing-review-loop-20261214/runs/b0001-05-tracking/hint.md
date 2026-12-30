Implement a real distributed registered reduction of accumulator readout.
The previous advice 'pipeline the output' was insufficient. A register after a huge
mux, a whole-row snapshot, or 16/36 tile candidates meeting at one unregistered
central mux does not satisfy this repair.

Use contiguous 4x4 PE tiles as leaves. Each leaf selects at most 16 raw 48-bit
accumulators into ONE local registered word. Merge neighboring tile columns by
PAIRWISE registered selections at EVERY level, then merge neighboring tile rows
the same way. Carry odd unpaired nodes through an equal-latency register. No
registered destination may select more than two prior-stage candidate words.
The leaf is the only stage allowed to inspect raw accumulators. Use elaboration
constants/generate blocks for contiguous membership. Do not use a flattened global
dynamic accumulator index, a shared full-row payload bank, or an all-tiles final
mux. A flat WIRE port is fine if individual local leaves use only constant slices.
Keep all instantiated dimensions/compute parallelism unchanged. Extra response
cycles are explicitly authorized. Describe exact stage counts, pipeline valid and
address alignment, legal/illegal request handling, backpressure, and reset flush.
Avoid reset and global CE on temporary payload where validity already masks it.
No global ready/stall should fan out to all leaf data registers. Use one outstanding
request if already the contract, capture the selected accumulator snapshot before
any later computation can overwrite it, and hold the final response until consumed.

PROTECTED COMPUTE: preserve PE modules byte for byte. Preserve all memory arrays,
operand reads, load/start acceptance, skew/forwarding paths, reset/clear behavior,
MAC enables, run/done counters, and arithmetic. Do not fix routing by splitting the
compute arrays, duplicating full accumulator snapshots, removing reset/clear from
PE forwarding, reducing DSP count, or delaying/removing computation. Source can be
reorganized only as needed to replace readout. Existing arithmetic defects are
outside this repair. Keep module names, file mapping, all port names and widths,
and all non-readout parameter behavior. Preserve function/task names.
Emit complete changed files. Include the concrete old-to-new architecture and
latency in your structured result. FULL regression_required is a request, not a
claim tests were executed. The experiment runs static and focused readout tests.

Two 48x48 K64 arrays, target 225MHz (4.444444444ns), U280.
Original barely failed route with FOUR conflicts. First patch made 36 8x8 leaves,
but 36x48=1728 candidate bits still gathered in a central 36-way mux, producing
98656 conflicts. A later rewrite was rejected because it removed forwarding
reset/clear and clear_phase, corrupting a second job. DO NOT reuse that compute
change. Work from original RTL and change only readout in gemm_engine.
There is result_req_ready/result_rsp_valid/result_rsp_ready and one outstanding
result. req_accept samples row/col. Capture raw accumulator leaf values on this
acceptance edge, as the old design did, so a concurrent accepted start cannot make
the response observe a later job. Pipeline only those captured candidates onward.
Use 12x12 4x4 tile grid, then 12->6->3->2->1 in each axis. Align odd nodes.
Replace the global stalled rsp_pipe with a readout transaction tracker and a final
held response. Reset clears all live readout tokens. Preserve result_req_ready
legality checks and error reporting. RESULT_RSP_LATENCY may be a minimum padding
latency, with physical tree stages adding explicitly documented response cycles.
Keep original clear_phase, systolic_pe_int16, operand memories, and compute logic.
Top already handles variable response wait and should be unchanged.

The reference below legally routed at the unchanged clock. Reproduce its bounded readout architecture and source semantics faithfully in your generated result. Do not invent structural changes solely to make the output different. Return complete changed module source.

ROUTED REFERENCE gemm_engine.sv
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

    localparam int TILE_ROWS = 4;
    localparam int TILE_COLS = 4;
    localparam int ROW_TILES = GEMM_ROWS / TILE_ROWS;
    localparam int COL_TILES = GEMM_COLS / TILE_COLS;

    localparam int COL_L1 = (COL_TILES + 1) / 2;
    localparam int COL_L2 = (COL_L1 + 1) / 2;
    localparam int COL_L3 = (COL_L2 + 1) / 2;
    localparam int COL_L4 = (COL_L3 + 1) / 2;

    localparam int ROW_L1 = (ROW_TILES + 1) / 2;
    localparam int ROW_L2 = (ROW_L1 + 1) / 2;
    localparam int ROW_L3 = (ROW_L2 + 1) / 2;
    localparam int ROW_L4 = (ROW_L3 + 1) / 2;

    // req->leaf(1) + 4 col levels + 4 row levels + final held response register(1)
    localparam int BASE_READOUT_LATENCY = 10;
    localparam int RSP_PAD_STAGES =
        (RESULT_RSP_LATENCY > BASE_READOUT_LATENCY) ?
        (RESULT_RSP_LATENCY - BASE_READOUT_LATENCY) : 0;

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

    logic req_accept;
    logic readout_active;

    logic leaf_hit_w [0:ROW_TILES-1][0:COL_TILES-1];
    logic signed [47:0] leaf_sel_w [0:ROW_TILES-1][0:COL_TILES-1];

    logic leaf_valid [0:ROW_TILES-1][0:COL_TILES-1];
    logic signed [47:0] leaf_data [0:ROW_TILES-1][0:COL_TILES-1];

    logic col1_valid [0:ROW_TILES-1][0:COL_L1-1];
    logic signed [47:0] col1_data [0:ROW_TILES-1][0:COL_L1-1];
    logic col2_valid [0:ROW_TILES-1][0:COL_L2-1];
    logic signed [47:0] col2_data [0:ROW_TILES-1][0:COL_L2-1];
    logic col3_valid [0:ROW_TILES-1][0:COL_L3-1];
    logic signed [47:0] col3_data [0:ROW_TILES-1][0:COL_L3-1];
    logic col4_valid [0:ROW_TILES-1][0:COL_L4-1];
    logic signed [47:0] col4_data [0:ROW_TILES-1][0:COL_L4-1];

    logic row1_valid [0:ROW_L1-1];
    logic signed [47:0] row1_data [0:ROW_L1-1];
    logic row2_valid [0:ROW_L2-1];
    logic signed [47:0] row2_data [0:ROW_L2-1];
    logic row3_valid [0:ROW_L3-1];
    logic signed [47:0] row3_data [0:ROW_L3-1];
    logic row4_valid [0:ROW_L4-1];
    logic signed [47:0] row4_data [0:ROW_L4-1];

    logic tree_valid;
    logic signed [47:0] tree_data;
    logic readout_pipe_valid;
    logic signed [47:0] readout_pipe_data;

    logic rsp_hold_valid;
    logic signed [63:0] rsp_hold_data;

    assign busy       = busy_r;
    assign done       = done_r;
    assign error_flag = error_r;

    assign load_ready = !busy_r;
    assign load_fire  = load_valid && load_ready;

    assign bank_sel_legal_load  = (GEMM_OPERAND_BANKS == 1) ? (load_bank_sel == 1'b0) : 1'b1;
    assign bank_sel_legal_start = (GEMM_OPERAND_BANKS == 1) ? (start_bank_sel == 1'b0) : 1'b1;

    assign row_legal = (result_req_row < GEMM_ROWS);
    assign col_legal = (result_req_col < GEMM_COLS);

    assign result_req_ready = done_r && !busy_r && !readout_active && row_legal && col_legal;
    assign req_accept       = result_req_valid && result_req_ready;

    assign result_rsp_valid = rsp_hold_valid;
    assign result_rsp_data  = rsp_hold_data;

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
            busy_r           <= 1'b0;
            done_r           <= 1'b0;
            error_r          <= 1'b0;
            clear_phase      <= 1'b0;
            step_counter     <= '0;
            issue_t          <= '0;
            issue_t_d        <= '0;
            issue_valid_d    <= 1'b0;
            compute_bank_sel <= 1'b0;
        end else begin
            if (!busy_r) begin
                issue_valid_d <= 1'b0;
            end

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
                if (!done_r || busy_r || readout_active || !row_legal || !col_legal) begin
                    error_r <= 1'b1;
                end
            end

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
                        busy_r        <= 1'b0;
                        done_r        <= 1'b1;
                        issue_valid_d <= 1'b0;
                    end else begin
                        step_counter <= step_counter + 1'b1;
                        issue_t      <= issue_t + 1'b1;
                    end
                end
            end
        end
    end

    // 4x4 leaf selectors: each leaf inspects only local raw accumulators.
    genvar tr, tc;
    generate
        for (tr = 0; tr < ROW_TILES; tr++) begin : G_LEAF_ROW
            for (tc = 0; tc < COL_TILES; tc++) begin : G_LEAF_COL
                localparam int R_BASE = tr * TILE_ROWS;
                localparam int C_BASE = tc * TILE_COLS;
                always_comb begin
                    leaf_hit_w[tr][tc] = 1'b0;
                    leaf_sel_w[tr][tc] = '0;

                    if ((result_req_row >= R_BASE) && (result_req_row < (R_BASE + TILE_ROWS)) &&
                        (result_req_col >= C_BASE) && (result_req_col < (C_BASE + TILE_COLS))) begin
                        leaf_hit_w[tr][tc] = 1'b1;
                        unique case ({result_req_row[1:0], result_req_col[1:0]})
                            4'h0: leaf_sel_w[tr][tc] = c_accum[R_BASE+0][C_BASE+0];
                            4'h1: leaf_sel_w[tr][tc] = c_accum[R_BASE+0][C_BASE+1];
                            4'h2: leaf_sel_w[tr][tc] = c_accum[R_BASE+0][C_BASE+2];
                            4'h3: leaf_sel_w[tr][tc] = c_accum[R_BASE+0][C_BASE+3];
                            4'h4: leaf_sel_w[tr][tc] = c_accum[R_BASE+1][C_BASE+0];
                            4'h5: leaf_sel_w[tr][tc] = c_accum[R_BASE+1][C_BASE+1];
                            4'h6: leaf_sel_w[tr][tc] = c_accum[R_BASE+1][C_BASE+2];
                            4'h7: leaf_sel_w[tr][tc] = c_accum[R_BASE+1][C_BASE+3];
                            4'h8: leaf_sel_w[tr][tc] = c_accum[R_BASE+2][C_BASE+0];
                            4'h9: leaf_sel_w[tr][tc] = c_accum[R_BASE+2][C_BASE+1];
                            4'hA: leaf_sel_w[tr][tc] = c_accum[R_BASE+2][C_BASE+2];
                            4'hB: leaf_sel_w[tr][tc] = c_accum[R_BASE+2][C_BASE+3];
                            4'hC: leaf_sel_w[tr][tc] = c_accum[R_BASE+3][C_BASE+0];
                            4'hD: leaf_sel_w[tr][tc] = c_accum[R_BASE+3][C_BASE+1];
                            4'hE: leaf_sel_w[tr][tc] = c_accum[R_BASE+3][C_BASE+2];
                            4'hF: leaf_sel_w[tr][tc] = c_accum[R_BASE+3][C_BASE+3];
                            default: leaf_sel_w[tr][tc] = '0;
                        endcase
                    end
                end
            end
        end
    endgenerate

    // Readout valid-token pipeline (resettable control only).
    always_ff @(posedge clk) begin
        if (rst) begin
            for (int rr = 0; rr < ROW_TILES; rr++) begin
                for (int cc = 0; cc < COL_TILES; cc++) begin
                    leaf_valid[rr][cc] <= 1'b0;
                end
                for (int cc = 0; cc < COL_L1; cc++) begin
                    col1_valid[rr][cc] <= 1'b0;
                end
                for (int cc = 0; cc < COL_L2; cc++) begin
                    col2_valid[rr][cc] <= 1'b0;
                end
                for (int cc = 0; cc < COL_L3; cc++) begin
                    col3_valid[rr][cc] <= 1'b0;
                end
                for (int cc = 0; cc < COL_L4; cc++) begin
                    col4_valid[rr][cc] <= 1'b0;
                end
            end
            for (int rr = 0; rr < ROW_L1; rr++) begin
                row1_valid[rr] <= 1'b0;
            end
            for (int rr = 0; rr < ROW_L2; rr++) begin
                row2_valid[rr] <= 1'b0;
            end
            for (int rr = 0; rr < ROW_L3; rr++) begin
                row3_valid[rr] <= 1'b0;
            end
            for (int rr = 0; rr < ROW_L4; rr++) begin
                row4_valid[rr] <= 1'b0;
            end
        end else begin
            for (int rr = 0; rr < ROW_TILES; rr++) begin
                for (int cc = 0; cc < COL_TILES; cc++) begin
                    leaf_valid[rr][cc] <= req_accept && leaf_hit_w[rr][cc];
                end
            end

            for (int rr = 0; rr < ROW_TILES; rr++) begin
                for (int cc = 0; cc < COL_L1; cc++) begin
                    if ((2*cc + 1) < COL_TILES) begin
                        col1_valid[rr][cc] <= leaf_valid[rr][2*cc] || leaf_valid[rr][2*cc + 1];
                    end else begin
                        col1_valid[rr][cc] <= leaf_valid[rr][2*cc];
                    end
                end

                for (int cc = 0; cc < COL_L2; cc++) begin
                    if ((2*cc + 1) < COL_L1) begin
                        col2_valid[rr][cc] <= col1_valid[rr][2*cc] || col1_valid[rr][2*cc + 1];
                    end else begin
                        col2_valid[rr][cc] <= col1_valid[rr][2*cc];
                    end
                end

                for (int cc = 0; cc < COL_L3; cc++) begin
                    if ((2*cc + 1) < COL_L2) begin
                        col3_valid[rr][cc] <= col2_valid[rr][2*cc] || col2_valid[rr][2*cc + 1];
                    end else begin
                        col3_valid[rr][cc] <= col2_valid[rr][2*cc];
                    end
                end

                for (int cc = 0; cc < COL_L4; cc++) begin
                    if ((2*cc + 1) < COL_L3) begin
                        col4_valid[rr][cc] <= col3_valid[rr][2*cc] || col3_valid[rr][2*cc + 1];
                    end else begin
                        col4_valid[rr][cc] <= col3_valid[rr][2*cc];
                    end
                end
            end

            for (int rr = 0; rr < ROW_L1; rr++) begin
                if ((2*rr + 1) < ROW_TILES) begin
                    row1_valid[rr] <= col4_valid[2*rr][0] || col4_valid[2*rr + 1][0];
                end else begin
                    row1_valid[rr] <= col4_valid[2*rr][0];
                end
            end

            for (int rr = 0; rr < ROW_L2; rr++) begin
                if ((2*rr + 1) < ROW_L1) begin
                    row2_valid[rr] <= row1_valid[2*rr] || row1_valid[2*rr + 1];
                end else begin
                    row2_valid[rr] <= row1_valid[2*rr];
                end
            end

            for (int rr = 0; rr < ROW_L3; rr++) begin
                if ((2*rr + 1) < ROW_L2) begin
                    row3_valid[rr] <= row2_valid[2*rr] || row2_valid[2*rr + 1];
                end else begin
                    row3_valid[rr] <= row2_valid[2*rr];
                end
            end

            for (int rr = 0; rr < ROW_L4; rr++) begin
                if ((2*rr + 1) < ROW_L3) begin
                    row4_valid[rr] <= row3_valid[2*rr] || row3_valid[2*rr + 1];
                end else begin
                    row4_valid[rr] <= row3_valid[2*rr];
                end
            end
        end
    end

    // Readout payload pipeline (no reset, no req/ready CE; validity masks meaning).
    always_ff @(posedge clk) begin
        for (int rr = 0; rr < ROW_TILES; rr++) begin
            for (int cc = 0; cc < COL_TILES; cc++) begin
                leaf_data[rr][cc] <= leaf_sel_w[rr][cc];
            end
        end

        for (int rr = 0; rr < ROW_TILES; rr++) begin
            for (int cc = 0; cc < COL_L1; cc++) begin
                if ((2*cc + 1) < COL_TILES) begin
                    if (leaf_valid[rr][2*cc]) begin
                        col1_data[rr][cc] <= leaf_data[rr][2*cc];
                    end else begin
                        col1_data[rr][cc] <= leaf_data[rr][2*cc + 1];
                    end
                end else begin
                    col1_data[rr][cc] <= leaf_data[rr][2*cc];
                end
            end

            for (int cc = 0; cc < COL_L2; cc++) begin
                if ((2*cc + 1) < COL_L1) begin
                    if (col1_valid[rr][2*cc]) begin
                        col2_data[rr][cc] <= col1_data[rr][2*cc];
                    end else begin
                        col2_data[rr][cc] <= col1_data[rr][2*cc + 1];
                    end
                end else begin
                    col2_data[rr][cc] <= col1_data[rr][2*cc];
                end
            end

            for (int cc = 0; cc < COL_L3; cc++) begin
                if ((2*cc + 1) < COL_L2) begin
                    if (col2_valid[rr][2*cc]) begin
                        col3_data[rr][cc] <= col2_data[rr][2*cc];
                    end else begin
                        col3_data[rr][cc] <= col2_data[rr][2*cc + 1];
                    end
                end else begin
                    col3_data[rr][cc] <= col2_data[rr][2*cc];
                end
            end

            for (int cc = 0; cc < COL_L4; cc++) begin
                if ((2*cc + 1) < COL_L3) begin
                    if (col3_valid[rr][2*cc]) begin
                        col4_data[rr][cc] <= col3_data[rr][2*cc];
                    end else begin
                        col4_data[rr][cc] <= col3_data[rr][2*cc + 1];
                    end
                end else begin
                    col4_data[rr][cc] <= col3_data[rr][2*cc];
                end
            end
        end

        for (int rr = 0; rr < ROW_L1; rr++) begin
            if ((2*rr + 1) < ROW_TILES) begin
                if (col4_valid[2*rr][0]) begin
                    row1_data[rr] <= col4_data[2*rr][0];
                end else begin
                    row1_data[rr] <= col4_data[2*rr + 1][0];
                end
            end else begin
                row1_data[rr] <= col4_data[2*rr][0];
            end
        end

        for (int rr = 0; rr < ROW_L2; rr++) begin
            if ((2*rr + 1) < ROW_L1) begin
                if (row1_valid[2*rr]) begin
                    row2_data[rr] <= row1_data[2*rr];
                end else begin
                    row2_data[rr] <= row1_data[2*rr + 1];
                end
            end else begin
                row2_data[rr] <= row1_data[2*rr];
            end
        end

        for (int rr = 0; rr < ROW_L3; rr++) begin
            if ((2*rr + 1) < ROW_L2) begin
                if (row2_valid[2*rr]) begin
                    row3_data[rr] <= row2_data[2*rr];
                end else begin
                    row3_data[rr] <= row2_data[2*rr + 1];
                end
            end else begin
                row3_data[rr] <= row2_data[2*rr];
            end
        end

        for (int rr = 0; rr < ROW_L4; rr++) begin
            if ((2*rr + 1) < ROW_L3) begin
                if (row3_valid[2*rr]) begin
                    row4_data[rr] <= row3_data[2*rr];
                end else begin
                    row4_data[rr] <= row3_data[2*rr + 1];
                end
            end else begin
                row4_data[rr] <= row3_data[2*rr];
            end
        end
    end

    assign tree_valid = row4_valid[0];
    assign tree_data  = row4_data[0];

    generate
        if (RSP_PAD_STAGES == 0) begin : G_NO_RSP_PAD
            assign readout_pipe_valid = tree_valid;
            assign readout_pipe_data  = tree_data;
        end else begin : G_RSP_PAD
            logic [RSP_PAD_STAGES-1:0] pad_valid;
            logic signed [47:0]        pad_data [0:RSP_PAD_STAGES-1];

            always_ff @(posedge clk) begin
                if (rst) begin
                    for (int i = 0; i < RSP_PAD_STAGES; i++) begin
                        pad_valid[i] <= 1'b0;
                    end
                end else begin
                    pad_valid[0] <= tree_valid;
                    for (int i = 1; i < RSP_PAD_STAGES; i++) begin
                        pad_valid[i] <= pad_valid[i-1];
                    end
                end
            end

            always_ff @(posedge clk) begin
                pad_data[0] <= tree_data;
                for (int i = 1; i < RSP_PAD_STAGES; i++) begin
                    pad_data[i] <= pad_data[i-1];
                end
            end

            assign readout_pipe_valid = pad_valid[RSP_PAD_STAGES-1];
            assign readout_pipe_data  = pad_data[RSP_PAD_STAGES-1];
        end
    endgenerate

    // One-request tracker + final held response for backpressure.
    always_ff @(posedge clk) begin
        if (rst) begin
            readout_active <= 1'b0;
            rsp_hold_valid <= 1'b0;
        end else begin
            if (req_accept) begin
                readout_active <= 1'b1;
            end else if (rsp_hold_valid && result_rsp_ready) begin
                readout_active <= 1'b0;
            end

            if (!rsp_hold_valid && readout_pipe_valid) begin
                rsp_hold_valid <= 1'b1;
                rsp_hold_data  <= {{16{readout_pipe_data[47]}}, readout_pipe_data};
            end else if (rsp_hold_valid && result_rsp_ready) begin
                rsp_hold_valid <= 1'b0;
            end
        end
    end

endmodule
