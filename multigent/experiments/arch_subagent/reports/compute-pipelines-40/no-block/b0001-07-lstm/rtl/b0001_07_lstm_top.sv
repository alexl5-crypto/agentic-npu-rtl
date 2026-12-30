module b0001_07_lstm_top #(
    parameter int ENGINE_COUNT    = 4,
    parameter int ROWS            = 64,
    parameter int LANES           = 16,
    parameter int K_DEPTH         = 512,
    parameter int K_WORDS         = 32,
    parameter int ACC_WIDTH       = 48,
    parameter int LOAD_DATA_WIDTH = 512,
    parameter int PIPE_STAGES_MAC = 6
) (
    input  logic                                             clk,
    input  logic                                             rst,
    input  logic                                             start_valid,
    output logic                                             start_ready,
    input  logic [ENGINE_COUNT-1:0]                          start_mask,
    input  logic [ENGINE_COUNT-1:0]                          sum_clear_mask,
    input  logic                                             load_valid,
    output logic                                             load_ready,
    input  logic [((ENGINE_COUNT>1)?$clog2(ENGINE_COUNT):1)-1:0] load_engine_id,
    input  logic                                             load_operand_sel,
    input  logic [((ROWS>1)?$clog2(ROWS):1)-1:0]             load_group_index,
    input  logic [((K_WORDS>1)?$clog2(K_WORDS):1)-1:0]       load_addr_word,
    input  logic [LOAD_DATA_WIDTH-1:0]                       load_data,
    input  logic                                             req_valid,
    output logic                                             req_ready,
    input  logic [((ENGINE_COUNT>1)?$clog2(ENGINE_COUNT):1)-1:0] req_engine_id,
    input  logic [((ROWS>1)?$clog2(ROWS):1)-1:0]             req_row_index,
    output logic                                             rsp_valid,
    input  logic                                             rsp_ready,
    output logic [((ENGINE_COUNT>1)?$clog2(ENGINE_COUNT):1)-1:0] rsp_engine_id,
    output logic [((ROWS>1)?$clog2(ROWS):1)-1:0]             rsp_row_index,
    output logic [1:0]                                       rsp_status,
    output logic signed [63:0]                               rsp_data,
    output logic [ENGINE_COUNT-1:0]                          engine_busy,
    output logic [ENGINE_COUNT-1:0]                          engine_done,
    output logic                                             error_pulse
);

    localparam int ENGINE_W = (ENGINE_COUNT > 1) ? $clog2(ENGINE_COUNT) : 1;
    localparam int ROW_W    = (ROWS > 1) ? $clog2(ROWS) : 1;
    localparam int K_W      = (K_WORDS > 1) ? $clog2(K_WORDS) : 1;

    logic [ENGINE_COUNT-1:0] eng_start_pulse;
    logic [ENGINE_COUNT-1:0] eng_sum_clear;
    logic [ENGINE_COUNT-1:0] eng_illegal_start;

    logic [ENGINE_COUNT-1:0] eng_w_load_en;

    logic [ENGINE_COUNT-1:0] eng_rd_req_valid;
    logic [ENGINE_COUNT-1:0][ROW_W-1:0] eng_rd_req_row;
    logic [ENGINE_COUNT-1:0] eng_rd_rsp_valid;
    logic [ENGINE_COUNT-1:0][1:0] eng_rd_rsp_status;
    logic [ENGINE_COUNT-1:0] eng_rd_rsp_ready;
    logic [ENGINE_COUNT-1:0][63:0] eng_rd_rsp_data;

    logic start_illegal;
    logic load_illegal;
    logic start_fire;
    logic load_fire;
    logic req_fire;

    logic vec_load_fire;
    logic w_load_fire;

    logic [ENGINE_COUNT-1:0] run_active;
    logic [ENGINE_COUNT-1:0][K_W-1:0] run_k_ctr;

    logic [ENGINE_COUNT-1:0] v_rd_en;
    logic [ENGINE_COUNT-1:0][K_W-1:0] v_rd_addr;

    logic [ENGINE_COUNT-1:0] v_word_valid_q;
    logic signed [ENGINE_COUNT-1:0][16*LANES-1:0] v_word_data_q;

    logic rsp_pending;
    logic [ENGINE_W-1:0] pending_engine;
    logic [ROW_W-1:0] pending_row;

    assign start_ready = ~rst;
    assign load_ready  = ~rst;
    assign req_ready   = (~rst) & (~rsp_pending);

    assign start_fire = start_valid & start_ready;
    assign load_fire  = load_valid  & load_ready;
    assign req_fire   = req_valid   & req_ready;

    assign start_illegal = (((start_mask & engine_busy) != '0) || (((sum_clear_mask & start_mask) != start_mask)));

    assign load_illegal = load_operand_sel
                        ? engine_busy[load_engine_id]
                        : ((|engine_busy) || (load_group_index != '0));

    assign vec_load_fire = load_fire & (~load_illegal) & (~load_operand_sel);
    assign w_load_fire   = load_fire & (~load_illegal) & load_operand_sel;

    genvar ge;
    generate
        for (ge = 0; ge < ENGINE_COUNT; ge++) begin : g_vec_mem
            (* ram_style = "block" *) logic [16*LANES-1:0] v_mem [0:K_WORDS-1];

            assign v_rd_en[ge]   = run_active[ge];
            assign v_rd_addr[ge] = run_k_ctr[ge];

            always_ff @(posedge clk) begin
                if (vec_load_fire) begin
                    v_mem[load_addr_word] <= load_data[16*LANES-1:0];
                end
                if (v_rd_en[ge]) begin
                    v_word_data_q[ge] <= $signed(v_mem[v_rd_addr[ge]]);
                end
                v_word_valid_q[ge] <= v_rd_en[ge];
            end
        end
    endgenerate

    integer ei;
    always_ff @(posedge clk) begin
        if (rst) begin
            error_pulse <= 1'b0;
            run_active  <= '0;
            for (ei = 0; ei < ENGINE_COUNT; ei++) begin
                run_k_ctr[ei] <= '0;
            end
            rsp_pending    <= 1'b0;
            pending_engine <= '0;
            pending_row    <= '0;
        end else begin
            error_pulse <= 1'b0;

            if (start_fire && start_illegal) begin
                error_pulse <= 1'b1;
            end
            if (load_fire && load_illegal) begin
                error_pulse <= 1'b1;
            end
            if (|eng_illegal_start) begin
                error_pulse <= 1'b1;
            end

            for (ei = 0; ei < ENGINE_COUNT; ei++) begin
                if (start_fire && (~start_illegal) && start_mask[ei]) begin
                    run_active[ei] <= 1'b1;
                    run_k_ctr[ei]  <= '0;
                end else if (run_active[ei]) begin
                    if (run_k_ctr[ei] == K_WORDS-1) begin
                        run_active[ei] <= 1'b0;
                    end else begin
                        run_k_ctr[ei] <= run_k_ctr[ei] + 1'b1;
                    end
                end
            end

            if (req_fire) begin
                rsp_pending    <= 1'b1;
                pending_engine <= req_engine_id;
                pending_row    <= req_row_index;
            end else if (rsp_pending && rsp_valid && rsp_ready) begin
                rsp_pending <= 1'b0;
            end
        end
    end

    integer ej;
    always_comb begin
        eng_start_pulse = '0;
        eng_sum_clear   = '0;
        eng_w_load_en   = '0;
        eng_rd_req_valid = '0;
        for (ej = 0; ej < ENGINE_COUNT; ej++) begin
            eng_rd_req_row[ej] = '0;
        end

        if (start_fire && (~start_illegal)) begin
            eng_start_pulse = start_mask;
            eng_sum_clear   = sum_clear_mask;
        end

        if (w_load_fire) begin
            eng_w_load_en[load_engine_id] = 1'b1;
        end

        if (req_fire) begin
            eng_rd_req_valid[req_engine_id] = 1'b1;
            eng_rd_req_row[req_engine_id]   = req_row_index;
        end
    end

    integer ek;
    always_comb begin
        rsp_valid     = 1'b0;
        rsp_status    = 2'b00;
        rsp_data      = '0;
        rsp_engine_id = pending_engine;
        rsp_row_index = pending_row;
        eng_rd_rsp_ready = '0;

        if (rsp_pending) begin
            rsp_valid  = eng_rd_rsp_valid[pending_engine];
            rsp_status = eng_rd_rsp_status[pending_engine];
            rsp_data   = $signed(eng_rd_rsp_data[pending_engine]);
            eng_rd_rsp_ready[pending_engine] = rsp_ready;
        end
    end

    generate
        for (ge = 0; ge < ENGINE_COUNT; ge++) begin : g_engines
            gemv_engine64x16 #(
                .ROWS(ROWS),
                .LANES(LANES),
                .K_DEPTH(K_DEPTH),
                .K_WORDS(K_WORDS),
                .ACC_WIDTH(ACC_WIDTH),
                .PIPE_STAGES_MAC(PIPE_STAGES_MAC)
            ) u_engine (
                .clk                (clk),
                .rst                (rst),
                .start_pulse        (eng_start_pulse[ge]),
                .sum_clear          (eng_sum_clear[ge]),
                .busy               (engine_busy[ge]),
                .done               (engine_done[ge]),
                .illegal_start_pulse(eng_illegal_start[ge]),
                .w_load_en          (eng_w_load_en[ge]),
                .w_load_row         (load_group_index),
                .w_load_addr        (load_addr_word),
                .w_load_data        (load_data[16*LANES-1:0]),
                .v_word_valid       (v_word_valid_q[ge]),
                .v_word_data        (v_word_data_q[ge]),
                .rd_req_valid       (eng_rd_req_valid[ge]),
                .rd_req_row         (eng_rd_req_row[ge]),
                .rd_rsp_valid       (eng_rd_rsp_valid[ge]),
                .rd_rsp_status      (eng_rd_rsp_status[ge]),
                .rd_rsp_data        (eng_rd_rsp_data[ge]),
                .rd_rsp_ready       (eng_rd_rsp_ready[ge])
            );
        end
    endgenerate

endmodule
