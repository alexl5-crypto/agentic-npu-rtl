module b0001_05_tracking_top #(
    parameter int ENGINES                    = 2,
    parameter int GEMM_ROWS                  = 48,
    parameter int GEMM_COLS                  = 48,
    parameter int K_DEPTH                    = 64,
    parameter int GEMM_OPERAND_BANKS         = 1,
    parameter int LOAD_LANES_PER_BEAT        = 32,
    parameter int BANK_SEL_W                 = 1,
    parameter int MAX_OUTSTANDING_RESULT_REQ = 1,
    parameter int RESULT_RSP_LATENCY         = 2
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               cmd_valid,
    output logic               cmd_ready,
    input  logic [4:0]         cmd_payload,
    input  logic               load_valid,
    output logic               load_ready,
    input  logic [511:0]       load_payload,
    input  logic               load_engine_id,
    input  logic               load_operand_sel,
    input  logic               load_bank_sel,
    input  logic               load_group_idx,
    input  logic [5:0]         load_k_addr,
    input  logic               result_req_valid,
    output logic               result_req_ready,
    input  logic [12:0]        result_req_payload,
    output logic               result_rsp_valid,
    input  logic               result_rsp_ready,
    output logic signed [63:0] result_rsp_payload,
    output logic [1:0]         busy,
    output logic [1:0]         done,
    output logic [1:0]         error
);

    localparam int ENG_W = (ENGINES <= 1) ? 1 : $clog2(ENGINES);

    logic [ENGINES-1:0] eng_busy;
    logic [ENGINES-1:0] eng_done;
    logic [ENGINES-1:0] eng_error;

    logic [ENGINES-1:0] eng_start_pulse;
    logic [ENGINES-1:0] eng_start_bank_sel;
    logic [ENGINES-1:0] eng_sum_clear;

    logic [ENGINES-1:0] eng_load_valid;
    logic [ENGINES-1:0] eng_load_ready;

    logic [ENGINES-1:0] eng_result_req_valid;
    logic [ENGINES-1:0] eng_result_req_ready;
    logic [ENGINES-1:0] eng_result_rsp_valid;
    logic [ENGINES-1:0] eng_result_rsp_ready;
    logic signed [63:0] eng_result_rsp_data [0:ENGINES-1];

    logic                  global_result_inflight;
    logic [ENG_W-1:0]      pending_result_engine;
    logic [ENG_W-1:0]      req_engine;
    logic [5:0]            req_row;
    logic [5:0]            req_col;

    assign req_engine = result_req_payload[0 +: ENG_W];
    assign req_row    = result_req_payload[6:1];
    assign req_col    = result_req_payload[12:7];

    // Start command routing.
    genvar gi;
    generate
        for (gi = 0; gi < ENGINES; gi++) begin : G_CMD
            assign eng_start_pulse[gi]   = cmd_valid && cmd_ready && cmd_payload[gi];
            assign eng_sum_clear[gi]     = cmd_payload[2];
            assign eng_start_bank_sel[gi]= (gi == 0) ? cmd_payload[3] : cmd_payload[4];
        end
    endgenerate

    always_comb begin
        cmd_ready = 1'b1;
        for (int i = 0; i < ENGINES; i++) begin
            if (cmd_payload[i] && eng_busy[i]) begin
                cmd_ready = 1'b0;
            end
        end
    end

    // Load routing: one targeted engine by metadata.
    generate
        for (gi = 0; gi < ENGINES; gi++) begin : G_LOAD_ROUTE
            assign eng_load_valid[gi] = load_valid && (load_engine_id == gi[0]);
        end
    endgenerate

    always_comb begin
        load_ready = 1'b0;
        for (int i = 0; i < ENGINES; i++) begin
            if (load_engine_id == i[0]) begin
                load_ready = eng_load_ready[i];
            end
        end
    end

    // Result request routing with global single outstanding request.
    generate
        for (gi = 0; gi < ENGINES; gi++) begin : G_REQ_ROUTE
            assign eng_result_req_valid[gi] = result_req_valid && !global_result_inflight && (req_engine == gi[0]);
        end
    endgenerate

    always_comb begin
        result_req_ready = 1'b0;
        if (!global_result_inflight) begin
            for (int i = 0; i < ENGINES; i++) begin
                if (req_engine == i[0]) begin
                    result_req_ready = eng_result_req_ready[i];
                end
            end
        end
    end

    // Response mux from pending engine.
    always_comb begin
        result_rsp_valid   = 1'b0;
        result_rsp_payload = '0;
        for (int i = 0; i < ENGINES; i++) begin
            eng_result_rsp_ready[i] = 1'b0;
            if (global_result_inflight && (pending_result_engine == i[0])) begin
                result_rsp_valid      = eng_result_rsp_valid[i];
                result_rsp_payload    = eng_result_rsp_data[i];
                eng_result_rsp_ready[i] = result_rsp_ready;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            global_result_inflight <= 1'b0;
            pending_result_engine  <= '0;
        end else begin
            if (!global_result_inflight && result_req_valid && result_req_ready) begin
                global_result_inflight <= 1'b1;
                pending_result_engine  <= req_engine;
            end else if (global_result_inflight && result_rsp_valid && result_rsp_ready) begin
                global_result_inflight <= 1'b0;
            end
        end
    end

    // Engine instantiation.
    generate
        for (gi = 0; gi < ENGINES; gi++) begin : G_ENG
            gemm_engine #(
                .GEMM_ROWS(GEMM_ROWS),
                .GEMM_COLS(GEMM_COLS),
                .K_DEPTH(K_DEPTH),
                .GEMM_OPERAND_BANKS(GEMM_OPERAND_BANKS),
                .LOAD_LANES_PER_BEAT(LOAD_LANES_PER_BEAT),
                .BANK_SEL_W(BANK_SEL_W),
                .RESULT_RSP_LATENCY(RESULT_RSP_LATENCY)
            ) u_engine (
                .clk(clk),
                .rst(rst),
                .start_pulse(eng_start_pulse[gi]),
                .start_bank_sel(eng_start_bank_sel[gi]),
                .sum_clear(eng_sum_clear[gi]),
                .busy(eng_busy[gi]),
                .done(eng_done[gi]),
                .error_flag(eng_error[gi]),
                .load_valid(eng_load_valid[gi]),
                .load_ready(eng_load_ready[gi]),
                .load_operand_sel(load_operand_sel),
                .load_bank_sel(load_bank_sel),
                .load_group_idx(load_group_idx),
                .load_k_addr(load_k_addr),
                .load_data(load_payload),
                .result_req_valid(eng_result_req_valid[gi]),
                .result_req_ready(eng_result_req_ready[gi]),
                .result_req_row(req_row),
                .result_req_col(req_col),
                .result_rsp_valid(eng_result_rsp_valid[gi]),
                .result_rsp_ready(eng_result_rsp_ready[gi]),
                .result_rsp_data(eng_result_rsp_data[gi])
            );
        end
    endgenerate

    assign busy  = eng_busy;
    assign done  = eng_done;
    assign error = eng_error;

endmodule
