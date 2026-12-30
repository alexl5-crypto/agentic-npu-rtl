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

Two 48x48 K96 arrays, target 225MHz (4.444444444ns), U280.
Original had 19865 conflicting nets after a prior placement failure demanded
44590 SLR crossings versus 23040 available. Original combinational row/column
grouping did not add data registers before rd1_data. First patch used 16 12x12
leaves and central final collection; route aborted at global congestion level7.
Second patch selected twelve interleaved row-offset lanes, each spanning four
nonadjacent rows and all48 columns (192 raw words per first register); it also
aborted at congestion7. Avoid these spatially scattered first-stage cones.
Use contiguous 4x4 leaves and the fully registered 12x12 two-axis tree. Preserve
the original compute and GEMM PE. result_read_mux currently assumes fixed s0/s1/s2
latency and treats missing engine valid as error. Replace only its readout wait
with a one-outstanding pending request that waits for the SELECTED engine's actual
result_valid, holds rsp_data/error under backpressure, and handles invalid requests
without issuing an engine read. Preserve request bitfield encoding and status.
Ports already include result_valid: no extra ports needed. Reset cancels pending
transactions. Explain which clock samples the accumulator relative to result_rd_en.

The reference below legally routed at the unchanged clock. Reproduce its bounded readout architecture and source semantics faithfully in your generated result. Do not invent structural changes solely to make the output different. Return complete changed module source.

ROUTED REFERENCE gemm_engine.sv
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

ROUTED REFERENCE result_read_mux.sv
module result_read_mux #(
    parameter int NUM_ENGINES   = 2,
    parameter int PE_ROWS       = 48,
    parameter int PE_COLS       = 48,
    parameter int ACC_W         = 48,
    parameter int RESULT_DATA_W = 64
) (
    input  logic clk,
    input  logic rst,
    input  logic req_valid,
    output logic req_ready,
    input  logic [15:0] req_index,
    input  logic [NUM_ENGINES-1:0] eng_done,
    input  logic signed [NUM_ENGINES*ACC_W-1:0] eng_result_data,
    input  logic [NUM_ENGINES-1:0] eng_result_valid,
    output logic [NUM_ENGINES-1:0] eng_result_rd_en,
    output logic [NUM_ENGINES*((PE_ROWS>1)?$clog2(PE_ROWS):1)-1:0] eng_result_row,
    output logic [NUM_ENGINES*((PE_COLS>1)?$clog2(PE_COLS):1)-1:0] eng_result_col,
    output logic rsp_valid,
    input  logic rsp_ready,
    output logic [RESULT_DATA_W-1:0] rsp_data,
    output logic rsp_error
);
    localparam int ENG_W = (NUM_ENGINES>1)?$clog2(NUM_ENGINES):1;
    localparam int ROW_W = (PE_ROWS>1)?$clog2(PE_ROWS):1;
    localparam int COL_W = (PE_COLS>1)?$clog2(PE_COLS):1;

    logic [NUM_ENGINES-1:0] eng_result_rd_en_r;
    logic [NUM_ENGINES*ROW_W-1:0] eng_result_row_r;
    logic [NUM_ENGINES*COL_W-1:0] eng_result_col_r;

    logic pending_valid;
    logic [ENG_W-1:0] pending_eng;

    logic rsp_valid_r;
    logic [RESULT_DATA_W-1:0] rsp_data_r;
    logic rsp_error_r;

    logic req_fire;
    logic [ENG_W-1:0] req_eng;
    logic [5:0] req_row6, req_col6;
    logic req_low_ok, req_eng_ok, req_row_ok, req_col_ok, req_done_ok, req_legal;

    logic signed [ACC_W-1:0] pending_sel_data;

    integer i;

    always_comb begin
        req_eng    = '0;
        req_eng[0] = req_index[15];
        req_row6   = req_index[14:9];
        req_col6   = req_index[8:3];

        req_low_ok  = (req_index[2:0] == 3'b000);
        req_eng_ok  = (req_eng < NUM_ENGINES);
        req_row_ok  = (req_row6 < PE_ROWS);
        req_col_ok  = (req_col6 < PE_COLS);
        req_done_ok = req_eng_ok ? eng_done[req_eng] : 1'b0;
        req_legal   = req_low_ok && req_eng_ok && req_row_ok && req_col_ok && req_done_ok;
    end

    assign req_ready = (!rst) && (!pending_valid) && (!rsp_valid_r);
    assign req_fire  = req_valid && req_ready;

    always_comb begin
        pending_sel_data = '0;
        for (i = 0; i < NUM_ENGINES; i++) begin
            if (pending_eng == i[ENG_W-1:0])
                pending_sel_data = eng_result_data[i*ACC_W +: ACC_W];
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            eng_result_rd_en_r <= '0;
            eng_result_row_r   <= '0;
            eng_result_col_r   <= '0;

            pending_valid <= 1'b0;
            pending_eng   <= '0;

            rsp_valid_r <= 1'b0;
            rsp_data_r  <= '0;
            rsp_error_r <= 1'b0;
        end else begin
            eng_result_rd_en_r <= '0;

            if (rsp_valid_r && rsp_ready)
                rsp_valid_r <= 1'b0;

            if (req_fire) begin
                if (req_legal) begin
                    pending_valid <= 1'b1;
                    pending_eng   <= req_eng;

                    eng_result_rd_en_r[req_eng] <= 1'b1;
                    eng_result_row_r[req_eng*ROW_W +: ROW_W] <= req_row6[ROW_W-1:0];
                    eng_result_col_r[req_eng*COL_W +: COL_W] <= req_col6[COL_W-1:0];
                end else begin
                    pending_valid <= 1'b0;
                    rsp_valid_r   <= 1'b1;
                    rsp_error_r   <= 1'b1;
                    rsp_data_r    <= '0;
                end
            end else if (pending_valid && !rsp_valid_r && eng_result_valid[pending_eng]) begin
                pending_valid <= 1'b0;
                rsp_valid_r   <= 1'b1;
                rsp_error_r   <= 1'b0;
                rsp_data_r    <= {{(RESULT_DATA_W-ACC_W){pending_sel_data[ACC_W-1]}}, pending_sel_data};
            end
        end
    end

    assign eng_result_rd_en = eng_result_rd_en_r;
    assign eng_result_row   = eng_result_row_r;
    assign eng_result_col   = eng_result_col_r;

    assign rsp_valid = rsp_valid_r;
    assign rsp_data  = rsp_data_r;
    assign rsp_error = rsp_error_r;

endmodule
