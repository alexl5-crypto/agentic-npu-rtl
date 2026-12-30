module gemm_engine #(
    parameter int GEMM_ROWS = 32,
    parameter int GEMM_COLS = 48,
    parameter int GEMM_K = 96,
    parameter int GEMM_BANKS = 1,
    parameter int K_MAX_SUPPORTED = 2048
) (
    input  logic clk,
    input  logic rst,
    input  logic load_valid,
    input  logic load_operand_sel,
    input  logic [((GEMM_BANKS>1)?$clog2(GEMM_BANKS):1)-1:0] load_bank_sel,
    input  logic [6:0] load_group_idx,
    input  logic [($clog2(K_MAX_SUPPORTED)>0?$clog2(K_MAX_SUPPORTED):1)-1:0] load_addr_k,
    input  logic [511:0] load_data_word,
    input  logic start_pulse,
    input  logic [((GEMM_BANKS>1)?$clog2(GEMM_BANKS):1)-1:0] start_bank_sel,
    input  logic clear_accum,
    input  logic read_req_valid,
    input  logic [($clog2(GEMM_ROWS)>0?$clog2(GEMM_ROWS):1)-1:0] read_row_idx,
    input  logic [($clog2(GEMM_COLS)>0?$clog2(GEMM_COLS):1)-1:0] read_col_idx,
    output logic signed [47:0] read_data_s48,
    output logic read_data_valid,
    output logic busy,
    output logic done_pulse,
    output logic error_sticky
);
    localparam int BANK_W = (GEMM_BANKS > 1) ? $clog2(GEMM_BANKS) : 1;
    localparam int K_W = (GEMM_K > 1) ? $clog2(GEMM_K+1) : 1;
    localparam int TOTAL_CYCLES = GEMM_K + GEMM_ROWS + GEMM_COLS + 8;
    localparam int TOTAL_W = (TOTAL_CYCLES > 1) ? $clog2(TOTAL_CYCLES+1) : 1;

    localparam int ROW_W = (GEMM_ROWS > 1) ? $clog2(GEMM_ROWS) : 1;
    localparam int COL_W = (GEMM_COLS > 1) ? $clog2(GEMM_COLS) : 1;

    localparam int ROW_STRIPE = 4;
    localparam int ROW_STRIPES = (GEMM_ROWS + ROW_STRIPE - 1) / ROW_STRIPE;
    localparam int ROW_STRIPE_W = (ROW_STRIPES > 1) ? $clog2(ROW_STRIPES) : 1;
    localparam int ROW_MERGE_LEVELS = (ROW_STRIPES > 1) ? $clog2(ROW_STRIPES) : 0;
    localparam int COL_MERGE_LEVELS = (GEMM_COLS > 1) ? $clog2(GEMM_COLS) : 0;
    localparam int READ_PIPE_STAGES = 1 + ROW_MERGE_LEVELS + COL_MERGE_LEVELS;
    localparam int ROW_STAGE_DIM = (ROW_MERGE_LEVELS > 0) ? ROW_MERGE_LEVELS : 1;
    localparam int COL_STAGE_DIM = (COL_MERGE_LEVELS > 0) ? COL_MERGE_LEVELS : 1;

    logic [BANK_W-1:0] active_bank;
    logic [K_W-1:0] k_count;
    logic [TOTAL_W-1:0] total_count;
    logic inject_valid_d1;
    logic clear_accum_pulse;

    logic signed [15:0] a_rd_data [0:GEMM_BANKS-1][0:GEMM_ROWS-1];
    logic signed [15:0] b_rd_data [0:GEMM_BANKS-1][0:GEMM_COLS-1];

    logic signed [15:0] a_in_raw [0:GEMM_ROWS-1];
    logic signed [15:0] b_in_raw [0:GEMM_COLS-1];
    logic signed [15:0] a_skew [0:GEMM_ROWS-1];
    logic signed [15:0] b_skew [0:GEMM_COLS-1];
    logic a_skew_v [0:GEMM_ROWS-1];
    logic b_skew_v [0:GEMM_COLS-1];

    logic signed [15:0] a_bus [0:GEMM_ROWS-1][0:GEMM_COLS];
    logic signed [15:0] b_bus [0:GEMM_ROWS][0:GEMM_COLS-1];
    logic v_a [0:GEMM_ROWS-1][0:GEMM_COLS];
    logic v_b [0:GEMM_ROWS][0:GEMM_COLS-1];

    logic signed [47:0] pe_accum [0:GEMM_ROWS-1][0:GEMM_COLS-1];

    (* shreg_extract = "no" *) logic [READ_PIPE_STAGES-1:0] read_valid_pipe;
    (* shreg_extract = "no" *) logic [ROW_STRIPE_W-1:0] read_row_stripe_pipe [0:READ_PIPE_STAGES-1];
    (* shreg_extract = "no" *) logic [COL_W-1:0] read_col_pipe [0:READ_PIPE_STAGES-1];

    logic signed [47:0] leaf_stage_data [0:ROW_STRIPES-1][0:GEMM_COLS-1];
    logic signed [47:0] row_stage_data [0:ROW_STAGE_DIM-1][0:ROW_STRIPES-1][0:GEMM_COLS-1];
    logic signed [47:0] row_selected_col [0:GEMM_COLS-1];
    logic signed [47:0] col_stage_data [0:COL_STAGE_DIM-1][0:GEMM_COLS-1];
    logic signed [47:0] read_tree_final;

    wire compute_rd_en = busy && (k_count < GEMM_K);

    genvar gb, gr, gc;
    generate
        for (gb = 0; gb < GEMM_BANKS; gb++) begin : G_A_BANK
            for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_A_ROW
                (* ram_style = "block" *) logic signed [15:0] a_mem [0:GEMM_K-1];
                localparam int ROW_GROUP = gr / 32;
                localparam int ROW_LANE  = gr % 32;
                always_ff @(posedge clk) begin
                    if (load_valid && (load_operand_sel == 1'b0) && (load_bank_sel == gb[BANK_W-1:0]) && (load_addr_k < GEMM_K) && (load_group_idx == ROW_GROUP[6:0])) begin
                        a_mem[load_addr_k] <= load_data_word[(ROW_LANE*16) +: 16];
                    end
                    if (compute_rd_en && (active_bank == gb[BANK_W-1:0]) && (k_count < GEMM_K)) begin
                        a_rd_data[gb][gr] <= a_mem[k_count];
                    end
                end
            end
        end

        for (gb = 0; gb < GEMM_BANKS; gb++) begin : G_B_BANK
            for (gc = 0; gc < GEMM_COLS; gc++) begin : G_B_COL
                (* ram_style = "block" *) logic signed [15:0] b_mem [0:GEMM_K-1];
                localparam int COL_GROUP = gc / 32;
                localparam int COL_LANE  = gc % 32;
                always_ff @(posedge clk) begin
                    if (load_valid && (load_operand_sel == 1'b1) && (load_bank_sel == gb[BANK_W-1:0]) && (load_addr_k < GEMM_K) && (load_group_idx == COL_GROUP[6:0])) begin
                        b_mem[load_addr_k] <= load_data_word[(COL_LANE*16) +: 16];
                    end
                    if (compute_rd_en && (active_bank == gb[BANK_W-1:0]) && (k_count < GEMM_K)) begin
                        b_rd_data[gb][gc] <= b_mem[k_count];
                    end
                end
            end
        end
    endgenerate

    integer i;
    always_comb begin
        for (i = 0; i < GEMM_ROWS; i++) a_in_raw[i] = a_rd_data[active_bank][i];
        for (i = 0; i < GEMM_COLS; i++) b_in_raw[i] = b_rd_data[active_bank][i];
    end

    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_A_SKEW
            if (gr == 0) begin
                assign a_skew[gr] = a_in_raw[gr];
                assign a_skew_v[gr] = inject_valid_d1;
            end else begin : G_A_S
                logic signed [15:0] sh_data [0:gr-1];
                logic sh_valid [0:gr-1];
                integer sd;
                always_ff @(posedge clk) begin
                    sh_data[0] <= a_in_raw[gr];
                    sh_valid[0] <= inject_valid_d1;
                    for (sd = 1; sd < gr; sd++) begin
                        sh_data[sd] <= sh_data[sd-1];
                        sh_valid[sd] <= sh_valid[sd-1];
                    end
                end
                assign a_skew[gr] = sh_data[gr-1];
                assign a_skew_v[gr] = sh_valid[gr-1];
            end
        end

        for (gc = 0; gc < GEMM_COLS; gc++) begin : G_B_SKEW
            if (gc == 0) begin
                assign b_skew[gc] = b_in_raw[gc];
                assign b_skew_v[gc] = inject_valid_d1;
            end else begin : G_B_S
                logic signed [15:0] sh_data [0:gc-1];
                logic sh_valid [0:gc-1];
                integer sd;
                always_ff @(posedge clk) begin
                    sh_data[0] <= b_in_raw[gc];
                    sh_valid[0] <= inject_valid_d1;
                    for (sd = 1; sd < gc; sd++) begin
                        sh_data[sd] <= sh_data[sd-1];
                        sh_valid[sd] <= sh_valid[sd-1];
                    end
                end
                assign b_skew[gc] = sh_data[gc-1];
                assign b_skew_v[gc] = sh_valid[gc-1];
            end
        end
    endgenerate

    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_BOUND_R
            assign a_bus[gr][0] = a_skew[gr];
            assign v_a[gr][0]   = a_skew_v[gr];
        end
        for (gc = 0; gc < GEMM_COLS; gc++) begin : G_BOUND_C
            assign b_bus[0][gc] = b_skew[gc];
            assign v_b[0][gc]   = b_skew_v[gc];
        end
    endgenerate

    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_PE_ROW
            for (gc = 0; gc < GEMM_COLS; gc++) begin : G_PE_COL
                logic pe_out_valid;
                gemm_pe u_pe (
                    .clk(clk),
                    .rst(rst),
                    .in_a(a_bus[gr][gc]),
                    .in_b(b_bus[gr][gc]),
                    .in_valid(v_a[gr][gc] & v_b[gr][gc]),
                    .clear_accum(clear_accum_pulse),
                    .out_a(a_bus[gr][gc+1]),
                    .out_b(b_bus[gr+1][gc]),
                    .out_valid(pe_out_valid),
                    .accum_out(pe_accum[gr][gc])
                );
                assign v_a[gr][gc+1] = pe_out_valid;
                assign v_b[gr+1][gc] = pe_out_valid;
            end
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done_pulse <= 1'b0;
            error_sticky <= 1'b0;
            active_bank <= '0;
            k_count <= '0;
            total_count <= '0;
            inject_valid_d1 <= 1'b0;
            clear_accum_pulse <= 1'b0;
        end else begin
            done_pulse <= 1'b0;
            clear_accum_pulse <= 1'b0;

            if (load_valid && busy) error_sticky <= 1'b1;

            if (start_pulse) begin
                if (busy) begin
                    error_sticky <= 1'b1;
                end else begin
                    busy <= 1'b1;
                    active_bank <= (GEMM_BANKS > 1) ? start_bank_sel : '0;
                    k_count <= '0;
                    total_count <= '0;
                    inject_valid_d1 <= 1'b0;
                    clear_accum_pulse <= clear_accum;
                end
            end else if (busy) begin
                total_count <= total_count + 1'b1;
                if (k_count < GEMM_K) k_count <= k_count + 1'b1;
                inject_valid_d1 <= compute_rd_en;

                if (total_count == TOTAL_CYCLES-1) begin
                    busy <= 1'b0;
                    done_pulse <= 1'b1;
                end
            end else begin
                inject_valid_d1 <= 1'b0;
            end
        end
    end

    integer rv;
    always_ff @(posedge clk) begin
        if (rst) begin
            read_valid_pipe <= '0;
        end else begin
            read_valid_pipe[0] <= read_req_valid;
            read_row_stripe_pipe[0] <= (read_row_idx >> 2);
            read_col_pipe[0] <= read_col_idx;
            for (rv = 1; rv < READ_PIPE_STAGES; rv++) begin
                read_valid_pipe[rv] <= read_valid_pipe[rv-1];
                read_row_stripe_pipe[rv] <= read_row_stripe_pipe[rv-1];
                read_col_pipe[rv] <= read_col_pipe[rv-1];
            end
        end
    end

    genvar rc, rs, lr, rl, rn, cl, cn;
    generate
        for (rc = 0; rc < GEMM_COLS; rc++) begin : G_READ_COL
            for (rs = 0; rs < ROW_STRIPES; rs++) begin : G_READ_STRIPE
                localparam int R_BASE = rs * ROW_STRIPE;
                logic signed [47:0] cand [0:3];

                for (lr = 0; lr < 4; lr++) begin : G_CAND
                    localparam int R_IDX = R_BASE + lr;
                    if (R_IDX < GEMM_ROWS) begin : G_CAND_V
                        assign cand[lr] = pe_accum[R_IDX][rc];
                    end else begin : G_CAND_Z
                        assign cand[lr] = '0;
                    end
                end

                always_ff @(posedge clk) begin
                    logic [1:0] off;
                    logic signed [47:0] sel;
                    sel = '0;
                    if ((read_row_idx >= R_BASE) && (read_row_idx < (R_BASE + ROW_STRIPE))) begin
                        off = read_row_idx - R_BASE;
                        case (off)
                            2'd0: sel = cand[0];
                            2'd1: sel = cand[1];
                            2'd2: sel = cand[2];
                            2'd3: sel = cand[3];
                            default: sel = '0;
                        endcase
                    end
                    leaf_stage_data[rs][rc] <= sel;
                end
            end

            for (rl = 0; rl < ROW_MERGE_LEVELS; rl++) begin : G_ROW_MERGE_LEVEL
                localparam int PREV_N = (ROW_STRIPES + (1 << rl) - 1) / (1 << rl);
                localparam int NEXT_N = (PREV_N + 1) / 2;
                localparam int SPAN = (1 << rl);
                for (rn = 0; rn < NEXT_N; rn++) begin : G_ROW_MERGE_NODE
                    localparam int LEFT_IDX = 2*rn;
                    localparam int RIGHT_IDX = 2*rn + 1;
                    localparam bit RIGHT_EXISTS = (RIGHT_IDX < PREV_N);
                    localparam int RIGHT_BASE = (2*rn + 1) * SPAN;
                    if (rl == 0) begin : G_ROW_FROM_LEAF
                        always_ff @(posedge clk) begin
                            if (RIGHT_EXISTS && (read_row_stripe_pipe[rl] >= RIGHT_BASE)) begin
                                row_stage_data[rl][rn][rc] <= leaf_stage_data[RIGHT_IDX][rc];
                            end else begin
                                row_stage_data[rl][rn][rc] <= leaf_stage_data[LEFT_IDX][rc];
                            end
                        end
                    end else begin : G_ROW_FROM_ROW
                        always_ff @(posedge clk) begin
                            if (RIGHT_EXISTS && (read_row_stripe_pipe[rl] >= RIGHT_BASE)) begin
                                row_stage_data[rl][rn][rc] <= row_stage_data[rl-1][RIGHT_IDX][rc];
                            end else begin
                                row_stage_data[rl][rn][rc] <= row_stage_data[rl-1][LEFT_IDX][rc];
                            end
                        end
                    end
                end
            end

            if (ROW_MERGE_LEVELS > 0) begin : G_ROW_SEL_M
                assign row_selected_col[rc] = row_stage_data[ROW_MERGE_LEVELS-1][0][rc];
            end else begin : G_ROW_SEL_L
                assign row_selected_col[rc] = leaf_stage_data[0][rc];
            end
        end

        for (cl = 0; cl < COL_MERGE_LEVELS; cl++) begin : G_COL_MERGE_LEVEL
            localparam int PREV_N = (GEMM_COLS + (1 << cl) - 1) / (1 << cl);
            localparam int NEXT_N = (PREV_N + 1) / 2;
            localparam int SPAN = (1 << cl);
            for (cn = 0; cn < NEXT_N; cn++) begin : G_COL_MERGE_NODE
                localparam int LEFT_IDX = 2*cn;
                localparam int RIGHT_IDX = 2*cn + 1;
                localparam bit RIGHT_EXISTS = (RIGHT_IDX < PREV_N);
                localparam int RIGHT_BASE = (2*cn + 1) * SPAN;
                if (cl == 0) begin : G_COL_FROM_ROW
                    always_ff @(posedge clk) begin
                        if (RIGHT_EXISTS && (read_col_pipe[ROW_MERGE_LEVELS + cl] >= RIGHT_BASE)) begin
                            col_stage_data[cl][cn] <= row_selected_col[RIGHT_IDX];
                        end else begin
                            col_stage_data[cl][cn] <= row_selected_col[LEFT_IDX];
                        end
                    end
                end else begin : G_COL_FROM_COL
                    always_ff @(posedge clk) begin
                        if (RIGHT_EXISTS && (read_col_pipe[ROW_MERGE_LEVELS + cl] >= RIGHT_BASE)) begin
                            col_stage_data[cl][cn] <= col_stage_data[cl-1][RIGHT_IDX];
                        end else begin
                            col_stage_data[cl][cn] <= col_stage_data[cl-1][LEFT_IDX];
                        end
                    end
                end
            end
        end
    endgenerate

    generate
        if (COL_MERGE_LEVELS > 0) begin : G_READ_FINAL_M
            assign read_tree_final = col_stage_data[COL_MERGE_LEVELS-1][0];
        end else begin : G_READ_FINAL_L
            assign read_tree_final = row_selected_col[0];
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
