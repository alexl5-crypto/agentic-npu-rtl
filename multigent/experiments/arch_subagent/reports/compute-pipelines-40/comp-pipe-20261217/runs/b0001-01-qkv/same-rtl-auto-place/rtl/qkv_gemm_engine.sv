module qkv_gemm_engine #(
    parameter int P_M             = 32,
    parameter int P_N             = 48,
    parameter int P_K             = 64,
    parameter int P_OPERAND_BANKS = 1
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    load_we,
    input  logic                    load_operand_is_a,
    input  logic                    load_bank_sel,
    input  logic                    load_group_idx,
    input  logic [10:0]             load_addr,
    input  logic [511:0]            load_data,
    input  logic                    start_pulse,
    input  logic                    start_bank_sel,
    input  logic                    sum_clear,
    output logic                    busy,
    output logic                    done,
    input  logic                    read_req_valid,
    input  logic [4:0]              read_row,
    input  logic [5:0]              read_col,
    output logic signed [47:0]      read_data,
    output logic                    read_data_valid,
    output logic                    read_data_error,
    output logic                    proto_error
);

    localparam int K_W = (P_K > 1) ? $clog2(P_K+1) : 1;
    localparam int TOTAL_CYCLES = P_K + P_M + P_N;
    localparam int WAVE_W = (TOTAL_CYCLES > 1) ? $clog2(TOTAL_CYCLES+1) : 1;
    localparam int ROWS_PER_TILE = 4;
    localparam int COLS_PER_TILE = 4;
    localparam int TILE_ROWS = (P_M + ROWS_PER_TILE - 1) / ROWS_PER_TILE;
    localparam int TILE_COLS = (P_N + COLS_PER_TILE - 1) / COLS_PER_TILE;
    localparam int ROW_MERGES = $clog2(TILE_ROWS);
    localparam int COL_MERGES = $clog2(TILE_COLS);
    localparam int READ_STAGES = 1 + (ROW_MERGES > COL_MERGES ? ROW_MERGES : COL_MERGES);

    logic [K_W-1:0]   k_count;
    logic [WAVE_W-1:0] wave_count;
    logic              active_bank;
    logic              ram_read_valid;

    logic signed [15:0] a_mem_rd [0:P_M-1][0:P_OPERAND_BANKS-1];
    logic signed [15:0] b_mem_rd [0:P_N-1][0:P_OPERAND_BANKS-1];
    logic signed [15:0] a_feed [0:P_M-1];
    logic signed [15:0] b_feed [0:P_N-1];

    logic signed [15:0] a_fwd [0:P_M-1][0:P_N-1];
    logic signed [15:0] b_fwd [0:P_M-1][0:P_N-1];
    logic signed [47:0] acc_mat [0:P_M-1][0:P_N-1];

    logic start_wave, last_wave;
    logic next_pe_active, next_pe_clear;
    logic clear_tiles [TILE_ROWS][TILE_COLS];
    logic active_tiles [TILE_ROWS][TILE_COLS];
    logic illegal_read;
    logic [READ_STAGES-1:0] read_errors;
    logic [4:0] local_read_row;
    logic [5:0] local_read_col;

    assign start_wave = !busy && start_pulse;
    assign last_wave = wave_count == WAVE_W'(TOTAL_CYCLES-1);
    assign next_pe_active = start_wave || (busy && !last_wave);
    assign next_pe_clear = start_wave && sum_clear;

    // Replicate only the run and clear state at the receiving PE tiles.
    // The next-state equations give the PEs the same cycles as engine busy
    // and its original one-cycle clear pulse, including the last wave.
    for (genvar r = 0; r < TILE_ROWS; r++) begin : g_control_row
        for (genvar c = 0; c < TILE_COLS; c++) begin : g_control_tile
            (* DONT_TOUCH = "TRUE" *) logic tile_active;
            (* DONT_TOUCH = "TRUE" *) logic tile_clear;

            always_ff @(posedge clk) begin
                if (rst) begin
                    tile_active <= 1'b0;
                    tile_clear <= 1'b0;
                end else begin
                    tile_active <= next_pe_active;
                    tile_clear <= next_pe_clear;
                end
            end

            assign active_tiles[r][c] = tile_active;
            assign clear_tiles[r][c] = tile_clear;
        end
    end

    assign illegal_read = busy || ({1'b0, read_row} >= 6'(P_M)) ||
                          ({1'b0, read_col} >= 7'(P_N));
    // Only the selected engine receives the request coordinates. This keeps
    // the registered select bits in distinct engine-specific logic cones.
    assign local_read_row = read_req_valid ? read_row : '0;
    assign local_read_col = read_req_valid ? read_col : '0;

    // Sample legality alongside the component's acceptance-edge snapshot.
    // A busy read still contributes its reserved, in-order zero/error beat.
    always_ff @(posedge clk) begin
        read_errors[0] <= !rst && read_req_valid && illegal_read;
        for (int stage = 1; stage < READ_STAGES; stage++) begin
            read_errors[stage] <= read_errors[stage-1];
        end
    end
    assign read_data_error = read_errors[READ_STAGES-1];

    always_ff @(posedge clk) begin
        if (rst) begin
            busy         <= 1'b0;
            done         <= 1'b0;
            proto_error  <= 1'b0;
            k_count      <= '0;
            wave_count   <= '0;
            active_bank  <= 1'b0;
            ram_read_valid<= 1'b0;
        end else begin
            ram_read_valid <= busy && (k_count < K_W'(P_K));
            if (load_we && busy) proto_error <= 1'b1;
            if (read_req_valid && illegal_read) proto_error <= 1'b1;

            if (busy) begin
                wave_count <= wave_count + 1'b1;
                if (k_count < P_K[K_W-1:0]) k_count <= k_count + 1'b1;
                if (last_wave) begin
                    busy       <= 1'b0;
                    done       <= 1'b1;
                    k_count    <= '0;
                    wave_count <= '0;
                end
            end else if (start_pulse) begin
                busy          <= 1'b1;
                done          <= 1'b0;
                active_bank   <= (P_OPERAND_BANKS == 1) ? 1'b0 : start_bank_sel;
                k_count       <= '0;
                wave_count    <= '0;
            end

            if (start_pulse && busy) proto_error <= 1'b1;
        end
    end

    for (genvar r = 0; r < P_M; r++) begin : g_a_row
        for (genvar b = 0; b < P_OPERAND_BANKS; b++) begin : g_a_bank
            (* ram_style = "block" *) logic signed [15:0] a_mem [0:P_K-1];
            logic signed [15:0] lane_val;
            if (r < 32) begin : g_a_lane
                assign lane_val = $signed(load_data[r*16 +: 16]);
            end else begin : g_a_lane_z
                assign lane_val = '0;
            end

            always_ff @(posedge clk) begin
                if (load_we && load_operand_is_a && !busy && (load_bank_sel == b[0]) && (load_addr < P_K[10:0]) && (load_group_idx == 1'b0)) begin
                    if (r < 32) a_mem[load_addr] <= lane_val;
                end
                if (busy && (active_bank == b[0]) && (k_count < P_K[K_W-1:0])) begin
                    a_mem_rd[r][b] <= a_mem[k_count];
                end
            end
        end
    end

    for (genvar c = 0; c < P_N; c++) begin : g_b_col
        for (genvar b = 0; b < P_OPERAND_BANKS; b++) begin : g_b_bank
            (* ram_style = "block" *) logic signed [15:0] b_mem [0:P_K-1];
            logic write_hit;
            logic signed [15:0] lane_val;

            if (c < 32) begin : g_b_g0
                assign write_hit = (load_group_idx == 1'b0);
                assign lane_val  = $signed(load_data[c*16 +: 16]);
            end else if (c < 64) begin : g_b_g1
                localparam int LANE = c - 32;
                assign write_hit = (load_group_idx == 1'b1);
                assign lane_val  = $signed(load_data[LANE*16 +: 16]);
            end else begin : g_b_ov
                assign write_hit = 1'b0;
                assign lane_val  = '0;
            end

            always_ff @(posedge clk) begin
                if (load_we && !load_operand_is_a && !busy && (load_bank_sel == b[0]) && (load_addr < P_K[10:0]) && write_hit) begin
                    b_mem[load_addr] <= lane_val;
                end
                if (busy && (active_bank == b[0]) && (k_count < P_K[K_W-1:0])) begin
                    b_mem_rd[c][b] <= b_mem[k_count];
                end
            end
        end
    end

    // Both RAM sides read the same K on the same edge. The read-valid
    // register admits the final RAM output even after k_count reaches K.
    logic [P_M*16-1:0] a_unskewed, a_skewed;
    logic [P_N*16-1:0] b_unskewed, b_skewed;
    for (genvar r = 0; r < P_M; r++) begin : g_a_feed
        assign a_unskewed[r*16 +: 16] = a_mem_rd[r][active_bank];
        assign a_feed[r] = $signed(a_skewed[r*16 +: 16]);
    end
    for (genvar c = 0; c < P_N; c++) begin : g_b_feed
        assign b_unskewed[c*16 +: 16] = b_mem_rd[c][active_bank];
        assign b_feed[c] = $signed(b_skewed[c*16 +: 16]);
    end
    cp_systolic_skew #(.LANES(P_M), .DATA_W(16)) u_a_skew (
        .clk(clk), .rst(rst), .in_valid(ram_read_valid), .in_data(a_unskewed), .out_data(a_skewed)
    );
    cp_systolic_skew #(.LANES(P_N), .DATA_W(16)) u_b_skew (
        .clk(clk), .rst(rst), .in_valid(ram_read_valid), .in_data(b_unskewed), .out_data(b_skewed)
    );

    for (genvar r = 0; r < P_M; r++) begin : g_pe_row
        for (genvar c = 0; c < P_N; c++) begin : g_pe_col
            logic signed [15:0] a_in_w;
            logic signed [15:0] b_in_w;

            if (c == 0) begin : g_ain0
                assign a_in_w = a_feed[r];
            end else begin : g_ainn
                assign a_in_w = a_fwd[r][c-1];
            end

            if (r == 0) begin : g_bin0
                assign b_in_w = b_feed[c];
            end else begin : g_binn
                assign b_in_w = b_fwd[r-1][c];
            end

            systolic_int16_pe u_pe (
                .clk      (clk),
                .rst_ctrl (rst),
                .en       (active_tiles[r / ROWS_PER_TILE][c / COLS_PER_TILE]),
                .clear_acc(clear_tiles[r / ROWS_PER_TILE][c / COLS_PER_TILE]),
                .a_in     (a_in_w),
                .b_in     (b_in_w),
                .a_out    (a_fwd[r][c]),
                .b_out    (b_fwd[r][c]),
                .acc_out  (acc_mat[r][c])
            );
        end
    end

    logic [P_M*P_N*48-1:0] read_words;
    for (genvar r = 0; r < P_M; r++) begin : g_results_row
        for (genvar c = 0; c < P_N; c++) begin : g_results_col
            assign read_words[(r*P_N+c)*48 +: 48] = acc_mat[r][c];
        end
    end

    cp_indexed_readout #(
        .ROWS(P_M), .COLS(P_N), .WORD_W(48), .TILE_ROWS(ROWS_PER_TILE), .TILE_COLS(COLS_PER_TILE),
        .ROW_W(5), .COL_W(6)
    ) u_result_readout (
        .clk(clk), .rst(rst), .in_valid(read_req_valid), .in_row(local_read_row),
        .in_col(local_read_col), .in_words(read_words), .out_valid(read_data_valid),
        .out_word(read_data)
    );

endmodule
