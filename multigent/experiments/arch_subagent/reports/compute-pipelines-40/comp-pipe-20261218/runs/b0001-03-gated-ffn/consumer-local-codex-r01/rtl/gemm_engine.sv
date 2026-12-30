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
    localparam int ADDR_W = $clog2(GEMM_K);
    localparam int KCNT_W = $clog2(GEMM_K+1);
    localparam int DIAGONALS = GEMM_ROWS + GEMM_COLS - 1;
    localparam int TOTAL_CYCLES = GEMM_K + DIAGONALS;
    localparam int RCNT_W = $clog2(TOTAL_CYCLES+1);

    logic active_bank_a, active_bank_b;
    logic [KCNT_W-1:0] issue_k;
    logic [RCNT_W-1:0] run_count;
    logic [ADDR_W-1:0] read_addr;
    logic start_fire, issue_valid, bram_valid;
    logic [DIAGONALS-1:0] clear_wave;

    assign start_fire = start && !busy;
    assign issue_valid = start_fire || (busy && issue_k < KCNT_W'(GEMM_K));
    assign read_addr = issue_k < KCNT_W'(GEMM_K) ? ADDR_W'(issue_k) : '0;

    // The BRAMs already read word zero in idle. On the launch edge that
    // synchronous read becomes the first valid beat, while the selected bank
    // is latched for the extra ingress registers on the following edge.
    always_ff @(posedge clk) begin
        if (rst) begin
            busy          <= 1'b0;
            done_pulse    <= 1'b0;
            issue_k       <= '0;
            run_count     <= '0;
            active_bank_a <= '0;
            active_bank_b <= '0;
            bram_valid    <= 1'b0;
            clear_wave    <= '0;
        end else begin
            done_pulse <= 1'b0;
            bram_valid <= issue_valid;
            clear_wave <= {clear_wave[DIAGONALS-2:0], start_fire && clear_sum};
            if (start_fire) begin
                busy          <= 1'b1;
                issue_k       <= KCNT_W'(1);
                run_count     <= '0;
                active_bank_a <= OPERAND_BANKS == 1 ? 1'b0 : start_bank_a;
                active_bank_b <= OPERAND_BANKS == 1 ? 1'b0 : start_bank_b;
            end else if (busy) begin
                run_count <= run_count + 1'b1;
                if (issue_valid)
                    issue_k <= issue_k + 1'b1;
                if (run_count == RCNT_W'(TOTAL_CYCLES-1)) begin
                    busy       <= 1'b0;
                    done_pulse <= 1'b1;
                    issue_k    <= '0;
                end
            end
        end
    end

    logic [GEMM_ROWS*16-1:0] a_words, a_edge;
    logic [GEMM_COLS*16-1:0] b_words, b_edge;

    for (genvar row = 0; row < GEMM_ROWS; row++) begin : GEN_A_ROW
        logic [15:0] bank_data [OPERAND_BANKS];
        for (genvar bank = 0; bank < OPERAND_BANKS; bank++) begin : GEN_A_BANK
            (* ram_style = "block" *) logic [15:0] a_mem [GEMM_K];
            always_ff @(posedge clk) begin
                if (load_valid && !busy && !load_operand && !load_group && load_bank == 1'(bank))
                    a_mem[load_addr] <= load_data[row*16 +: 16];
                bank_data[bank] <= a_mem[read_addr];
            end
        end
        assign a_words[row*16 +: 16] = bank_data[active_bank_a];
    end

    for (genvar col = 0; col < GEMM_COLS; col++) begin : GEN_B_COL
        localparam int GROUP = col / 32;
        localparam int LANE = col % 32;
        logic [15:0] bank_data [OPERAND_BANKS];
        for (genvar bank = 0; bank < OPERAND_BANKS; bank++) begin : GEN_B_BANK
            (* ram_style = "block" *) logic [15:0] b_mem [GEMM_K];
            always_ff @(posedge clk) begin
                if (load_valid && !busy && load_operand && load_group == 1'(GROUP) && load_bank == 1'(bank))
                    b_mem[load_addr] <= load_data[LANE*16 +: 16];
                bank_data[bank] <= b_mem[read_addr];
            end
        end
        assign b_words[col*16 +: 16] = bank_data[active_bank_b];
    end

    cp_p3_ffn_wave_ingress #(.LANES(GEMM_ROWS)) u_a_ingress (
        .clk(clk), .rst(rst), .in_valid(bram_valid), .in_words(a_words), .out_words(a_edge)
    );
    cp_p3_ffn_wave_ingress #(.LANES(GEMM_COLS)) u_b_ingress (
        .clk(clk), .rst(rst), .in_valid(bram_valid), .in_words(b_words), .out_words(b_edge)
    );

    logic signed [15:0] a_link [GEMM_ROWS][GEMM_COLS];
    logic signed [15:0] b_link [GEMM_ROWS][GEMM_COLS];
    logic [GEMM_ROWS*GEMM_COLS*ACC_W-1:0] result_words;

    for (genvar row = 0; row < GEMM_ROWS; row++) begin : GEN_PE_ROW
        for (genvar col = 0; col < GEMM_COLS; col++) begin : GEN_PE_COL
            wire signed [15:0] a_in = (col == 0) ? a_edge[row*16 +: 16] : a_link[row][col-1];
            wire signed [15:0] b_in = (row == 0) ? b_edge[col*16 +: 16] : b_link[row-1][col];
            wire signed [ACC_W-1:0] accumulator;

            // The matched k values arrive together, with a zero-valued bubble
            // in both inputs between jobs. Adding zero preserves each local
            // result without imposing an engine-wide PE clock enable.
            gemm_pe #(.ACC_W(ACC_W)) u_pe (
                .clk(clk), .rst(rst),
                .a_in(a_in), .b_in(b_in),
                .a_out(a_link[row][col]), .b_out(b_link[row][col]),
                .mac_en(1'b1), .clear_sum(clear_wave[row+col]), .sum_out(accumulator)
            );
            assign result_words[(row*GEMM_COLS+col)*ACC_W +: ACC_W] = accumulator;
        end
    end

    // Each first-stage register captures the selected word among 16 adjacent
    // PEs. Upper coordinate bits select registered scalar words at later stages.
    // The top already reserves a single scalar response at acceptance.
    cp_indexed_readout #(
        .ROWS(GEMM_ROWS), .COLS(GEMM_COLS), .WORD_W(ACC_W), .TILE_ROWS(4), .TILE_COLS(4)
    ) u_result_selector (
        .clk(clk), .rst(rst),
        .in_valid(read_req), .in_row(read_row), .in_col(read_col), .in_words(result_words),
        .out_valid(read_data_valid), .out_word(read_data)
    );
endmodule
