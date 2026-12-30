module gemv_engine64x16 #(
    parameter int ROWS            = 64,
    parameter int LANES           = 16,
    parameter int K_DEPTH         = 512,
    parameter int K_WORDS         = 32,
    parameter int ACC_WIDTH       = 48,
    parameter int PIPE_STAGES_MAC = 6
) (
    input  logic                                       clk,
    input  logic                                       rst,
    input  logic                                       start_pulse,
    input  logic                                       sum_clear,
    output logic                                       busy,
    output logic                                       done,
    output logic                                       illegal_start_pulse,
    input  logic                                       w_load_en,
    input  logic [((ROWS>1)?$clog2(ROWS):1)-1:0]      w_load_row,
    input  logic [((K_WORDS>1)?$clog2(K_WORDS):1)-1:0] w_load_addr,
    input  logic [16*LANES-1:0]                       w_load_data,
    input  logic                                       v_word_valid,
    input  logic signed [16*LANES-1:0]                v_word_data,
    input  logic                                       rd_req_valid,
    input  logic [((ROWS>1)?$clog2(ROWS):1)-1:0]      rd_req_row,
    output logic                                       rd_rsp_valid,
    output logic [1:0]                                 rd_rsp_status,
    output logic signed [63:0]                         rd_rsp_data,
    input  logic                                       rd_rsp_ready
);

    localparam int ROW_W      = (ROWS > 1) ? $clog2(ROWS) : 1;
    localparam int K_W        = (K_WORDS > 1) ? $clog2(K_WORDS) : 1;
    localparam int K_CNT_W    = ((K_WORDS+1) > 1) ? $clog2(K_WORDS+1) : 1;
    localparam int DRAIN_W    = ((PIPE_STAGES_MAC+1) > 1) ? $clog2(PIPE_STAGES_MAC+1) : 1;

    typedef enum logic [1:0] {S_IDLE, S_RUN, S_DRAIN, S_DONE} state_t;
    state_t state;

    logic [K_CNT_W-1:0] k_word_counter;
    logic [DRAIN_W-1:0] drain_counter;

    logic signed [ACC_WIDTH-1:0] acc_reg [0:ROWS-1];

    logic [16*LANES-1:0] w_rd_word [0:ROWS-1];
    logic [LANES*32-1:0] prod_bus [0:ROWS-1];
    logic signed [47:0] red_sum [0:ROWS-1];
    logic red_valid [0:ROWS-1];

    logic signed [16*LANES-1:0] v_word_d1;
    logic s1_valid;

    logic rd_hold_valid;
    logic [1:0] rd_hold_status;
    logic signed [63:0] rd_hold_data;

    logic run_consume;

    // Local registered weight-load command pipeline (authorized timing repair)
    logic                  w_load_cmd_q;
    logic [ROW_W-1:0]      w_load_row_q;
    logic [K_W-1:0]        w_load_addr_q;
    logic [16*LANES-1:0]   w_load_data_q;

    integer r;

    assign busy = (state == S_RUN) || (state == S_DRAIN);
    assign done = (state == S_DONE);

    assign run_consume = (state == S_RUN) && v_word_valid;

    genvar gr, gl;
    generate
        for (gr = 0; gr < ROWS; gr++) begin : g_row_bank
            localparam int ROW_IDX = gr;
            logic row_we_local;
            (* ram_style = "block" *) logic [16*LANES-1:0] w_mem [0:K_WORDS-1];

            assign row_we_local = w_load_cmd_q && (w_load_row_q == ROW_IDX[ROW_W-1:0]);

            always_ff @(posedge clk) begin
                if (row_we_local) begin
                    w_mem[w_load_addr_q] <= w_load_data_q;
                end
                if (run_consume) begin
                    w_rd_word[gr] <= w_mem[k_word_counter[K_W-1:0]];
                end
            end

            for (gl = 0; gl < LANES; gl++) begin : g_lane_mul
                assign prod_bus[gr][32*gl +: 32] =
                    $signed(w_rd_word[gr][16*gl +: 16]) * $signed(v_word_d1[16*gl +: 16]);
            end

            dot16_reduce_tree #(
                .LANES(LANES)
            ) u_reduce (
                .clk       (clk),
                .en        (s1_valid),
                .din       ($signed(prod_bus[gr])),
                .dout      (red_sum[gr]),
                .dout_valid(red_valid[gr])
            );
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            state               <= S_IDLE;
            k_word_counter      <= '0;
            drain_counter       <= '0;
            illegal_start_pulse <= 1'b0;
            v_word_d1           <= '0;
            s1_valid            <= 1'b0;
            rd_hold_valid       <= 1'b0;
            rd_hold_status      <= 2'b00;
            rd_hold_data        <= '0;
            w_load_cmd_q        <= 1'b0;
            w_load_row_q        <= '0;
            w_load_addr_q       <= '0;
            w_load_data_q       <= '0;
        end else begin
            illegal_start_pulse <= 1'b0;

            // Capture accepted top-level load beat into local registered control/data
            w_load_cmd_q <= w_load_en;
            if (w_load_en) begin
                w_load_row_q  <= w_load_row;
                w_load_addr_q <= w_load_addr;
                w_load_data_q <= w_load_data;
            end

            s1_valid <= run_consume;
            if (run_consume) begin
                v_word_d1 <= v_word_data;
            end

            for (r = 0; r < ROWS; r++) begin
                if (red_valid[r]) begin
                    acc_reg[r] <= acc_reg[r] + $signed(red_sum[r]);
                end
            end

            if (rd_hold_valid && rd_rsp_ready) begin
                rd_hold_valid <= 1'b0;
            end
            if ((!rd_hold_valid) && rd_req_valid) begin
                rd_hold_valid <= 1'b1;
                if (state == S_DONE) begin
                    rd_hold_status <= 2'b00;
                    rd_hold_data   <= $signed({{16{acc_reg[rd_req_row][47]}}, acc_reg[rd_req_row][47:0]});
                end else begin
                    rd_hold_status <= 2'b01;
                    rd_hold_data   <= 64'sd0;
                end
            end

            case (state)
                S_IDLE: begin
                    if (start_pulse) begin
                        if (sum_clear) begin
                            for (r = 0; r < ROWS; r++) begin
                                acc_reg[r] <= '0;
                            end
                            k_word_counter <= '0;
                            drain_counter  <= '0;
                            state          <= S_RUN;
                        end
                    end
                end

                S_RUN: begin
                    if (start_pulse) begin
                        illegal_start_pulse <= 1'b1;
                    end

                    if (run_consume) begin
                        if (k_word_counter == K_WORDS-1) begin
                            k_word_counter <= '0;
                            drain_counter  <= '0;
                            state          <= S_DRAIN;
                        end else begin
                            k_word_counter <= k_word_counter + 1'b1;
                        end
                    end
                end

                S_DRAIN: begin
                    if (start_pulse) begin
                        illegal_start_pulse <= 1'b1;
                    end

                    if (drain_counter == PIPE_STAGES_MAC-1) begin
                        state <= S_DONE;
                    end else begin
                        drain_counter <= drain_counter + 1'b1;
                    end
                end

                S_DONE: begin
                    if (start_pulse) begin
                        if (sum_clear) begin
                            for (r = 0; r < ROWS; r++) begin
                                acc_reg[r] <= '0;
                            end
                            k_word_counter <= '0;
                            drain_counter  <= '0;
                            state          <= S_RUN;
                        end
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

    assign rd_rsp_valid  = rd_hold_valid;
    assign rd_rsp_status = rd_hold_status;
    assign rd_rsp_data   = rd_hold_data;

endmodule
