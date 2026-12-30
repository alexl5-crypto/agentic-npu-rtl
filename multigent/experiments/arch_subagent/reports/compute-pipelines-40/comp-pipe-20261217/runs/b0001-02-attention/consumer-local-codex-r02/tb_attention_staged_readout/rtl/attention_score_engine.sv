module attention_score_engine #(
    parameter int TILE_M           = 32,
    parameter int TILE_N           = 32,
    parameter int TILE_K           = 64,
    parameter int OPERAND_W        = 16,
    parameter int ACCUM_W          = 48,
    parameter int LOAD_BUS_W       = 512,
    parameter int OPERAND_BUFFERS  = 1,
    parameter int MAC_PIPE_STAGES  = 1
) (
    input  logic                           clk,
    input  logic                           rst,

    input  logic                           load_valid,
    output logic                           load_ready,
    input  logic                           load_operand_sel,
    input  logic                           load_bank_sel,
    input  logic [4:0]                     load_group_idx,
    input  logic [$clog2(TILE_K)-1:0]      load_k_addr,
    input  logic [LOAD_BUS_W-1:0]          load_data,

    input  logic                           start_pulse,
    input  logic                           sum_clear,
    input  logic                           compute_bank_sel,

    input  logic                           result_req_valid,
    output logic                           result_req_ready,
    input  logic [4:0]                     result_req_row,
    input  logic [4:0]                     result_req_col,
    output logic                           result_rsp_valid,
    input  logic                           result_rsp_ready,
    output logic [63:0]                    result_rsp_data,

    output logic                           busy,
    output logic                           done,
    output logic                           error
);

    localparam int LANES_PER_BEAT = LOAD_BUS_W / OPERAND_W;
    localparam int K_ADDR_W       = (TILE_K <= 1) ? 1 : $clog2(TILE_K);
    // The address and synchronous bank read place the first word on the array
    // boundary two cycles after the raw wavefront schedule starts.
    localparam int RUN_CYCLES     = TILE_K + TILE_M + TILE_N + MAC_PIPE_STAGES;
    localparam int RUN_CNT_W      = (RUN_CYCLES <= 1) ? 1 : $clog2(RUN_CYCLES + 1);
    localparam int GROUP_A_MAX    = (TILE_M + LANES_PER_BEAT - 1) / LANES_PER_BEAT;
    localparam int GROUP_B_MAX    = (TILE_N + LANES_PER_BEAT - 1) / LANES_PER_BEAT;

    logic [RUN_CNT_W-1:0] run_count;
    logic                 compute_bank_active;

    logic [K_ADDR_W-1:0] a_raddr [0:TILE_M-1];
    logic [K_ADDR_W-1:0] b_raddr [0:TILE_N-1];

    logic                        a_we    [0:TILE_M-1][0:OPERAND_BUFFERS-1];
    logic signed [OPERAND_W-1:0] a_wdata [0:TILE_M-1][0:OPERAND_BUFFERS-1];
    logic signed [OPERAND_W-1:0] a_rdata [0:TILE_M-1][0:OPERAND_BUFFERS-1];

    logic                        b_we    [0:TILE_N-1][0:OPERAND_BUFFERS-1];
    logic signed [OPERAND_W-1:0] b_wdata [0:TILE_N-1][0:OPERAND_BUFFERS-1];
    logic signed [OPERAND_W-1:0] b_rdata [0:TILE_N-1][0:OPERAND_BUFFERS-1];

    logic signed [OPERAND_W-1:0] a_selected [0:TILE_M-1];
    logic signed [OPERAND_W-1:0] b_selected [0:TILE_N-1];

    logic signed [OPERAND_W-1:0] a_skew [0:TILE_M-1][0:TILE_M-1];
    logic signed [OPERAND_W-1:0] b_skew [0:TILE_N-1][0:TILE_N-1];

    logic signed [OPERAND_W-1:0] a_edge [0:TILE_M-1];
    logic signed [OPERAND_W-1:0] b_edge [0:TILE_N-1];

    logic signed [OPERAND_W-1:0] a_bus [0:TILE_M-1][0:TILE_N];
    logic signed [OPERAND_W-1:0] b_bus [0:TILE_M][0:TILE_N-1];
    logic signed [ACCUM_W-1:0]   accum_mat [0:TILE_M-1][0:TILE_N-1];

    logic read_issue_valid_q;
    logic read_data_valid_q;

    // The whole engine advances together. One common enable avoids
    // artificial clock-enable boundaries in neighboring forwarding chains.
    logic run_step;
    localparam int DIAGONALS = TILE_M + TILE_N - 1;
    logic [DIAGONALS-1:0] clear_wave;
    logic launch_fire;
    logic start_bank_legal;

    logic load_k_legal;
    logic load_bank_legal;
    logic load_group_legal;
    logic load_legal;

    logic row_legal;
    logic col_legal;

    wire [TILE_M*TILE_N*ACCUM_W-1:0] read_words;
    logic readout_valid;
    logic [ACCUM_W-1:0] readout_word;
    logic read_in_flight;
    logic req_accept;

    integer r, c, b, i, d;
    integer idx;

    assign load_ready = ~busy;

    assign load_k_legal     = (load_k_addr < TILE_K);
    assign load_bank_legal  = (load_bank_sel < OPERAND_BUFFERS);
    assign load_group_legal = (load_operand_sel == 1'b0) ? (load_group_idx < GROUP_A_MAX) : (load_group_idx < GROUP_B_MAX);
    assign load_legal       = load_k_legal && load_bank_legal && load_group_legal;

    assign start_bank_legal = (compute_bank_sel < OPERAND_BUFFERS);
    assign launch_fire      = start_pulse && (~busy) && start_bank_legal;

    assign run_step = busy;

    // The clear pulse is seeded only by an accepted clear job. Diagonal d
    // observes it on active edge d+1. No per-tile phase decode, register
    // locks, or busy qualification is needed on the way to the DSP mode.
    // RUN_CYCLES exceeds DIAGONALS, so a pulse exits before the next job.
    always_ff @(posedge clk) begin
        if (rst) begin
            clear_wave <= '0;
        end else begin
            clear_wave[0] <= launch_fire && sum_clear;
            for (int s = 1; s < DIAGONALS; s = s + 1)
                clear_wave[s] <= clear_wave[s-1];
        end
    end

    assign row_legal = (result_req_row < TILE_M);
    assign col_legal = (result_req_col < TILE_N);

    always_comb begin
        for (r = 0; r < TILE_M; r = r + 1) begin
            a_selected[r] = '0;
            for (b = 0; b < OPERAND_BUFFERS; b = b + 1) begin
                if (b == compute_bank_active)
                    a_selected[r] = a_rdata[r][b];
            end
        end

        for (c = 0; c < TILE_N; c = c + 1) begin
            b_selected[c] = '0;
            for (b = 0; b < OPERAND_BUFFERS; b = b + 1) begin
                if (b == compute_bank_active)
                    b_selected[c] = b_rdata[c][b];
            end
        end
    end

    always_comb begin
        for (r = 0; r < TILE_M; r = r + 1) begin
            for (b = 0; b < OPERAND_BUFFERS; b = b + 1) begin
                a_we[r][b]    = 1'b0;
                a_wdata[r][b] = '0;
            end
        end
        for (c = 0; c < TILE_N; c = c + 1) begin
            for (b = 0; b < OPERAND_BUFFERS; b = b + 1) begin
                b_we[c][b]    = 1'b0;
                b_wdata[c][b] = '0;
            end
        end

        if (load_valid && (~busy) && load_legal) begin
            if (load_operand_sel == 1'b0) begin
                for (i = 0; i < LANES_PER_BEAT; i = i + 1) begin
                    idx = (load_group_idx * LANES_PER_BEAT) + i;
                    if (idx < TILE_M) begin
                        a_we[idx][load_bank_sel]    = 1'b1;
                        a_wdata[idx][load_bank_sel] = $signed(load_data[OPERAND_W*i +: OPERAND_W]);
                    end
                end
            end else begin
                for (i = 0; i < LANES_PER_BEAT; i = i + 1) begin
                    idx = (load_group_idx * LANES_PER_BEAT) + i;
                    if (idx < TILE_N) begin
                        b_we[idx][load_bank_sel]    = 1'b1;
                        b_wdata[idx][load_bank_sel] = $signed(load_data[OPERAND_W*i +: OPERAND_W]);
                    end
                end
            end
        end
    end

    genvar gr, gb;
    generate
        for (gr = 0; gr < TILE_M; gr = gr + 1) begin : gen_a_rows
            for (gb = 0; gb < OPERAND_BUFFERS; gb = gb + 1) begin : gen_a_banks
                (* ram_style = "block" *) logic signed [OPERAND_W-1:0] mem [0:TILE_K-1];
                logic signed [OPERAND_W-1:0] rd_q;
                always_ff @(posedge clk) begin
                    if (a_we[gr][gb]) begin
                        mem[load_k_addr] <= a_wdata[gr][gb];
                    end
                    rd_q <= mem[a_raddr[gr]];
                end
                assign a_rdata[gr][gb] = rd_q;
            end
        end

        for (gr = 0; gr < TILE_N; gr = gr + 1) begin : gen_b_cols
            for (gb = 0; gb < OPERAND_BUFFERS; gb = gb + 1) begin : gen_b_banks
                (* ram_style = "block" *) logic signed [OPERAND_W-1:0] mem [0:TILE_K-1];
                logic signed [OPERAND_W-1:0] rd_q;
                always_ff @(posedge clk) begin
                    if (b_we[gr][gb]) begin
                        mem[load_k_addr] <= b_wdata[gr][gb];
                    end
                    rd_q <= mem[b_raddr[gr]];
                end
                assign b_rdata[gr][gb] = rd_q;
            end
        end
    endgenerate

    genvar ge;
    generate
        for (ge = 0; ge < TILE_M; ge = ge + 1) begin : gen_a_edge
            assign a_edge[ge] = a_skew[ge][ge];
        end
        for (ge = 0; ge < TILE_N; ge = ge + 1) begin : gen_b_edge
            assign b_edge[ge] = b_skew[ge][ge];
        end
    endgenerate

    genvar pr, pc;
    generate
        for (pr = 0; pr < TILE_M; pr = pr + 1) begin : gen_row
            assign a_bus[pr][0] = a_edge[pr];
            for (pc = 0; pc < TILE_N; pc = pc + 1) begin : gen_col
                if (pr == 0) begin
                    assign b_bus[0][pc] = b_edge[pc];
                end
                systolic_pe_int16_int48 #(
                    .OPERAND_W(OPERAND_W),
                    .ACCUM_W(ACCUM_W),
                    .MAC_PIPE_STAGES(MAC_PIPE_STAGES)
                ) u_pe (
                    .clk       (clk),
                    .rst       (rst),
                    .clear     (clear_wave[pr + pc]),
                    .step_valid(run_step),
                    .a_in      (a_bus[pr][pc]),
                    .b_in      (b_bus[pr][pc]),
                    .a_out     (a_bus[pr][pc+1]),
                    .b_out     (b_bus[pr+1][pc]),
                    .accum_out (accum_mat[pr][pc])
                );
            end
        end
    endgenerate

    for (genvar row = 0; row < TILE_M; row++) begin : gen_read_row
        for (genvar col = 0; col < TILE_N; col++) begin : gen_read_col
            assign read_words[(row*TILE_N+col)*ACCUM_W +: ACCUM_W] = accum_mat[row][col];
        end
    end

    assign result_req_ready = done && !read_in_flight && !result_rsp_valid &&
                              row_legal && col_legal;
    assign req_accept = result_req_valid && result_req_ready;

    // Local leaves sample the old job's sums at the request edge, including
    // when a start for the next job is accepted on that same edge.
    cp_indexed_readout #(
        .ROWS(TILE_M), .COLS(TILE_N), .WORD_W(ACCUM_W),
        .TILE_ROWS(4), .TILE_COLS(4), .ROW_W(5), .COL_W(5)
    ) u_result_readout (
        .clk(clk), .rst(rst), .in_valid(req_accept),
        .in_row(result_req_row), .in_col(result_req_col), .in_words(read_words),
        .out_valid(readout_valid), .out_word(readout_word)
    );

    // The top reserves one public slot through external acceptance. A fixed-
    // latency read can always write this engine's response register, which
    // remains stable under backpressure even if the next job starts.
    always_ff @(posedge clk) begin
        if (rst) begin
            read_in_flight <= 1'b0;
            result_rsp_valid <= 1'b0;
            result_rsp_data <= 64'd0;
        end else begin
            if (req_accept)
                read_in_flight <= 1'b1;

            if (readout_valid) begin
                read_in_flight <= 1'b0;
                result_rsp_valid <= 1'b1;
                result_rsp_data <= {{(64-ACCUM_W){readout_word[ACCUM_W-1]}}, readout_word};
            end else if (result_rsp_valid && result_rsp_ready) begin
                result_rsp_valid <= 1'b0;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done <= 1'b0;
            error <= 1'b0;
            run_count <= '0;
            compute_bank_active <= 1'b0;
            read_issue_valid_q <= 1'b0;
            read_data_valid_q <= 1'b0;
            for (r = 0; r < TILE_M; r = r + 1) begin
                a_raddr[r] <= '0;
                for (d = 0; d < TILE_M; d = d + 1) begin
                    a_skew[r][d] <= '0;
                end
            end
            for (c = 0; c < TILE_N; c = c + 1) begin
                b_raddr[c] <= '0;
                for (d = 0; d < TILE_N; d = d + 1) begin
                    b_skew[c][d] <= '0;
                end
            end
        end else begin
            if (load_valid && (busy || (~load_legal))) begin
                error <= 1'b1;
            end

            if (start_pulse && busy) begin
                error <= 1'b1;
            end
            if (start_pulse && (~busy) && (~start_bank_legal)) begin
                error <= 1'b1;
            end

            if (launch_fire) begin
                busy <= 1'b1;
                done <= 1'b0;
                run_count <= '0;
                compute_bank_active <= compute_bank_sel;
                read_issue_valid_q <= 1'b0;
                read_data_valid_q <= 1'b0;
                for (r = 0; r < TILE_M; r = r + 1) begin
                    a_raddr[r] <= '0;
                    for (d = 0; d < TILE_M; d = d + 1) begin
                        a_skew[r][d] <= '0;
                    end
                end
                for (c = 0; c < TILE_N; c = c + 1) begin
                    b_raddr[c] <= '0;
                    for (d = 0; d < TILE_N; d = d + 1) begin
                        b_skew[c][d] <= '0;
                    end
                end
            end else if (busy) begin
                read_data_valid_q  <= read_issue_valid_q;
                read_issue_valid_q <= (run_count < TILE_K);

                for (r = 0; r < TILE_M; r = r + 1) begin
                    if (run_count < TILE_K)
                        a_raddr[r] <= run_count[K_ADDR_W-1:0];
                    else
                        a_raddr[r] <= '0;
                end
                for (c = 0; c < TILE_N; c = c + 1) begin
                    if (run_count < TILE_K)
                        b_raddr[c] <= run_count[K_ADDR_W-1:0];
                    else
                        b_raddr[c] <= '0;
                end

                for (r = 0; r < TILE_M; r = r + 1) begin
                    a_skew[r][0] <= read_data_valid_q ? a_selected[r] : '0;
                    for (d = 1; d < TILE_M; d = d + 1) begin
                        a_skew[r][d] <= a_skew[r][d-1];
                    end
                end
                for (c = 0; c < TILE_N; c = c + 1) begin
                    b_skew[c][0] <= read_data_valid_q ? b_selected[c] : '0;
                    for (d = 1; d < TILE_N; d = d + 1) begin
                        b_skew[c][d] <= b_skew[c][d-1];
                    end
                end

                if (run_count == (RUN_CYCLES-1)) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                    read_issue_valid_q <= 1'b0;
                    read_data_valid_q <= 1'b0;
                end else begin
                    run_count <= run_count + 1'b1;
                end
            end
        end
    end

endmodule
