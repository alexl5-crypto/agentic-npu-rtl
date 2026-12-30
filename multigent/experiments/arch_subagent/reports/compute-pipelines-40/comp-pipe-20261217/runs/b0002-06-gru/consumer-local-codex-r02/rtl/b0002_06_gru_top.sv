module b0002_06_gru_top #(
    parameter int ENGINE_COUNT = 3,
    parameter int ROWS = 96,
    parameter int LANES = 16,
    parameter int K = 1024,
    parameter int K_WORDS = 64,
    parameter int ACC_W = 48,
    parameter int LOAD_CTRL_W = 32,
    parameter int START_CTRL_W = 32,
    parameter int RESULT_REQ_W = 16,
    parameter int PIPE_DOT_LAT = 4
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    cmd_valid,
    output logic                    cmd_ready,
    input  logic [START_CTRL_W-1:0] cmd_payload,
    input  logic                    load_ctrl_valid,
    output logic                    load_ctrl_ready,
    input  logic [LOAD_CTRL_W-1:0]  load_ctrl_payload,
    input  logic                    load_data_valid,
    output logic                    load_data_ready,
    input  logic [511:0]            load_data_payload,
    input  logic                    result_req_valid,
    output logic                    result_req_ready,
    input  logic [RESULT_REQ_W-1:0] result_req_payload,
    output logic                    result_rsp_valid,
    input  logic                    result_rsp_ready,
    output logic [63:0]             result_rsp_payload,
    output logic [ENGINE_COUNT-1:0] busy,
    output logic [ENGINE_COUNT-1:0] done,
    output logic [ENGINE_COUNT-1:0] error
);

    localparam int MAX_LOAD_TRANSFERS  = 18624;
    localparam int MAX_RESULT_REQUESTS = 288;
    localparam int ENG_ID_W = (ENGINE_COUNT <= 1) ? 1 : $clog2(ENGINE_COUNT);
    localparam int LOAD_CNT_W = (MAX_LOAD_TRANSFERS <= 1) ? 1 : $clog2(MAX_LOAD_TRANSFERS + 1);
    localparam int REQ_CNT_W  = (MAX_RESULT_REQUESTS <= 1) ? 1 : $clog2(MAX_RESULT_REQUESTS + 1);

    logic [ENGINE_COUNT-1:0] loader_wr_fire;
    logic [1:0]              loader_wr_operand_kind;
    logic [6:0]              loader_wr_row_idx;
    logic [5:0]              loader_wr_word_addr;
    logic [255:0]            loader_wr_data_256;
    logic [ENGINE_COUNT-1:0] loader_error;

    logic [ENGINE_COUNT-1:0] eng_start_pulse;
    logic [ENGINE_COUNT-1:0] eng_clear_accum;

    logic [ENGINE_COUNT-1:0] eng_read_req_valid;
    logic [ENGINE_COUNT-1:0] eng_read_req_ready;
    logic [ENGINE_COUNT-1:0] eng_read_rsp_valid;
    logic [ENGINE_COUNT-1:0] eng_read_rsp_ready;
    logic [63:0]             eng_read_rsp_data [0:ENGINE_COUNT-1];
    logic [ENGINE_COUNT-1:0] eng_error_pulse;

    logic [ENG_ID_W-1:0] req_engine_idx;
    logic [6:0]          req_row_idx;
    logic                req_eng_valid;
    logic                req_row_valid;
    logic                req_outstanding;
    logic [ENG_ID_W-1:0] rsp_engine_idx;

    logic [2:0] start_mask_raw;
    logic [2:0] clear_mask_raw;
    logic       cmd_opcode_ok;
    logic       cmd_selected_busy;
    logic       cmd_can_accept;
    logic       cmd_fire;

    logic [LOAD_CNT_W-1:0] load_accept_counter;
    logic [REQ_CNT_W-1:0]  result_request_counter;

    integer i;

    assign start_mask_raw = cmd_payload[10:8];
    assign clear_mask_raw = cmd_payload[13:11];
    assign cmd_opcode_ok  = (cmd_payload[7:0] == 8'h01);

    always_comb begin
        cmd_selected_busy = 1'b0;
        for (int j = 0; j < ENGINE_COUNT; j++) begin
            if (start_mask_raw[j] && busy[j]) cmd_selected_busy = 1'b1;
        end
    end

    assign cmd_can_accept = cmd_opcode_ok && !cmd_selected_busy;
    assign cmd_ready = cmd_can_accept;
    assign cmd_fire  = cmd_valid && cmd_ready;

    always_comb begin
        for (int j = 0; j < ENGINE_COUNT; j++) begin
            eng_start_pulse[j] = cmd_fire && start_mask_raw[j];
            eng_clear_accum[j] = cmd_fire && clear_mask_raw[j];
        end
    end

    assign req_engine_idx = result_req_payload[1:0];
    assign req_row_idx    = result_req_payload[8:2];
    assign req_eng_valid  = (req_engine_idx < ENGINE_COUNT);
    assign req_row_valid  = (req_row_idx < ROWS);

    always_comb begin
        for (int j = 0; j < ENGINE_COUNT; j++) begin
            eng_read_req_valid[j] = 1'b0;
            eng_read_rsp_ready[j] = 1'b0;
        end

        if (!req_outstanding && result_req_valid && req_eng_valid && req_row_valid) begin
            eng_read_req_valid[req_engine_idx] = 1'b1;
        end

        if (req_outstanding) begin
            eng_read_rsp_ready[rsp_engine_idx] = result_rsp_ready;
        end
    end

    assign result_req_ready = (!req_outstanding) && req_eng_valid && req_row_valid && eng_read_req_ready[req_engine_idx];

    assign result_rsp_valid   = req_outstanding ? eng_read_rsp_valid[rsp_engine_idx] : 1'b0;
    assign result_rsp_payload = req_outstanding ? eng_read_rsp_data[rsp_engine_idx]  : 64'd0;

    gru_loader_ctrl #(
        .ENGINE_COUNT(ENGINE_COUNT),
        .ROWS(ROWS),
        .K_WORDS(K_WORDS),
        .LOAD_CTRL_W(LOAD_CTRL_W)
    ) u_loader_ctrl (
        .clk(clk),
        .rst(rst),
        .load_ctrl_valid(load_ctrl_valid),
        .load_ctrl_ready(load_ctrl_ready),
        .load_ctrl_payload(load_ctrl_payload),
        .load_data_valid(load_data_valid),
        .load_data_ready(load_data_ready),
        .load_data_payload(load_data_payload),
        .engine_busy(busy),
        .wr_fire(loader_wr_fire),
        .wr_operand_kind(loader_wr_operand_kind),
        .wr_row_idx(loader_wr_row_idx),
        .wr_word_addr(loader_wr_word_addr),
        .wr_data_256(loader_wr_data_256),
        .load_error(loader_error)
    );

    genvar gi;
    generate
        for (gi = 0; gi < ENGINE_COUNT; gi++) begin : g_engines
            gru_gemv_engine #(
                .ROWS(ROWS),
                .LANES(LANES),
                .K(K),
                .K_WORDS(K_WORDS),
                .ACC_W(ACC_W),
                .PIPE_DOT_LAT(PIPE_DOT_LAT)
            ) u_engine (
                .clk(clk),
                .rst(rst),
                .start_pulse(eng_start_pulse[gi]),
                .clear_accum(eng_clear_accum[gi]),
                .wr_fire(loader_wr_fire[gi]),
                .wr_operand_kind(loader_wr_operand_kind),
                .wr_row_idx(loader_wr_row_idx),
                .wr_word_addr(loader_wr_word_addr),
                .wr_data_256(loader_wr_data_256),
                .read_req_valid(eng_read_req_valid[gi]),
                .read_req_ready(eng_read_req_ready[gi]),
                .read_req_row(req_row_idx),
                .read_rsp_valid(eng_read_rsp_valid[gi]),
                .read_rsp_ready(eng_read_rsp_ready[gi]),
                .read_rsp_data(eng_read_rsp_data[gi]),
                .busy(busy[gi]),
                .done(done[gi]),
                .error_set(eng_error_pulse[gi])
            );
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            error <= '0;
            req_outstanding <= 1'b0;
            rsp_engine_idx <= '0;
            load_accept_counter <= '0;
            result_request_counter <= '0;
        end else begin
            if (cmd_valid && !cmd_can_accept) begin
                for (i = 0; i < ENGINE_COUNT; i++) begin
                    if (start_mask_raw[i]) error[i] <= 1'b1;
                end
            end

            if (result_req_valid && !req_outstanding && req_eng_valid && !req_row_valid) begin
                error[req_engine_idx] <= 1'b1;
            end

            for (i = 0; i < ENGINE_COUNT; i++) begin
                if (loader_error[i])   error[i] <= 1'b1;
                if (eng_error_pulse[i]) error[i] <= 1'b1;
            end

            if ((|loader_wr_fire) && (load_accept_counter < MAX_LOAD_TRANSFERS[LOAD_CNT_W-1:0])) begin
                load_accept_counter <= load_accept_counter + 1'b1;
            end

            if (result_req_valid && result_req_ready) begin
                req_outstanding <= 1'b1;
                rsp_engine_idx <= req_engine_idx;
                if (result_request_counter < MAX_RESULT_REQUESTS[REQ_CNT_W-1:0]) begin
                    result_request_counter <= result_request_counter + 1'b1;
                end
            end

            if (result_rsp_valid && result_rsp_ready) begin
                req_outstanding <= 1'b0;
            end
        end
    end

endmodule
