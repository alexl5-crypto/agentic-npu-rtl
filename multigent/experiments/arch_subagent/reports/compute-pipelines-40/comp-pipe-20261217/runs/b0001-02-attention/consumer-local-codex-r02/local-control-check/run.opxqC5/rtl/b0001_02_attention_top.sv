module b0001_02_attention_top #(
    parameter int NUM_ENGINES      = 4,
    parameter int TILE_M           = 32,
    parameter int TILE_N           = 32,
    parameter int TILE_K           = 64,
    parameter int OPERAND_W        = 16,
    parameter int ACCUM_W          = 48,
    parameter int LOAD_BUS_W       = 512,
    parameter int OPERAND_BUFFERS  = 1,
    parameter int MAC_PIPE_STAGES  = 1
) (
    input  logic                   clk,
    input  logic                   rst,

    input  logic                   load_ctrl_valid,
    output logic                   load_ctrl_ready,
    input  logic [19:0]            load_ctrl_payload,

    input  logic                   load_data_valid,
    output logic                   load_data_ready,
    input  logic [LOAD_BUS_W-1:0]  load_data_payload,

    input  logic                   start_valid,
    output logic                   start_ready,
    input  logic [11:0]            start_payload,

    input  logic                   result_req_valid,
    output logic                   result_req_ready,
    input  logic [11:0]            result_req_payload,

    output logic                   result_rsp_valid,
    input  logic                   result_rsp_ready,
    output logic [63:0]            result_rsp_payload,

    output logic [NUM_ENGINES-1:0] engine_busy,
    output logic [NUM_ENGINES-1:0] engine_done,
    output logic [NUM_ENGINES-1:0] sticky_error
);

    localparam int K_ADDR_W = (TILE_K <= 1) ? 1 : $clog2(TILE_K);

    logic [1:0] load_engine_id;
    localparam int COMMAND_W = 20 + LOAD_BUS_W;
    logic load_ingress_ready;
    logic [NUM_ENGINES*COMMAND_W-1:0] load_commands;
    logic [NUM_ENGINES-1:0] pending_loads;
    logic valid_load_pair;

    assign valid_load_pair = load_ctrl_valid && load_data_valid &&
                             load_engine_id_valid && !engine_busy[load_engine_id];
    cp_load_dispatch #(.CMD_W(COMMAND_W), .DESTS(NUM_ENGINES), .DEST_W(2)) u_load_queue (
        .clk(clk), .rst(rst), .in_valid(valid_load_pair), .in_ready(load_ingress_ready),
        .in_dest(load_engine_id), .in_cmd({load_ctrl_payload,load_data_payload}),
        .out_valid(pending_loads), .out_ready(eng_load_ready), .out_cmd(load_commands)
    );

    logic [1:0] result_engine_id;
    logic [4:0] result_row_idx;
    logic [4:0] result_col_idx;

    logic [NUM_ENGINES-1:0] eng_load_ready;
    logic [NUM_ENGINES-1:0] eng_result_req_ready;
    logic [NUM_ENGINES-1:0] eng_result_rsp_valid;
    logic [63:0]            eng_result_rsp_data [0:NUM_ENGINES-1];

    logic [NUM_ENGINES-1:0] eng_load_valid;
    logic [NUM_ENGINES-1:0] eng_start_pulse;
    logic [NUM_ENGINES-1:0] eng_sum_clear;
    logic [NUM_ENGINES-1:0] eng_compute_bank_sel;
    logic [NUM_ENGINES-1:0] eng_result_req_valid;
    logic [NUM_ENGINES-1:0] eng_result_rsp_ready;

    logic load_engine_id_valid;
    logic result_engine_id_valid;
    logic load_pair_ready;
    logic load_pair_accept;
    logic start_accept;
    logic result_req_accept;
    logic result_pending;

    logic [NUM_ENGINES-1:0] result_req_sel_oh;
    logic [NUM_ENGINES-1:0] result_pending_sel_oh;
    logic                    selected_result_req_ready;
    logic [1:0]              pending_engine_id;

    integer i;

    assign load_engine_id   = load_ctrl_payload[19:18];
    assign result_engine_id = result_req_payload[11:10];
    assign result_row_idx   = result_req_payload[9:5];
    assign result_col_idx   = result_req_payload[4:0];

    always_comb begin
        load_engine_id_valid   = (load_engine_id < NUM_ENGINES);
        result_engine_id_valid = (result_engine_id < NUM_ENGINES);

        if (load_engine_id_valid) begin
            load_pair_ready = load_ingress_ready && !engine_busy[load_engine_id];
        end else begin
            load_pair_ready = 1'b1;
        end

        load_ctrl_ready = load_pair_ready && load_data_valid;
        load_data_ready = load_pair_ready && load_ctrl_valid;
        load_pair_accept = load_ctrl_valid && load_ctrl_ready && load_data_valid && load_data_ready;

        start_ready  = !(|(pending_loads & start_payload[NUM_ENGINES-1:0]));
        if (load_pair_accept && load_engine_id_valid && start_payload[load_engine_id])
            start_ready = 1'b0;
        start_accept = start_valid && start_ready;

        result_req_sel_oh = '0;
        if (result_engine_id_valid) begin
            result_req_sel_oh[result_engine_id] = 1'b1;
        end

        selected_result_req_ready = 1'b0;
        for (i = 0; i < NUM_ENGINES; i = i + 1) begin
            if (result_req_sel_oh[i]) begin
                selected_result_req_ready = eng_result_req_ready[i];
            end
        end

        result_req_ready  = (~result_pending) && result_engine_id_valid && selected_result_req_ready;
        result_req_accept = result_req_valid && result_req_ready;

        result_pending_sel_oh = '0;
        if (pending_engine_id < NUM_ENGINES) begin
            result_pending_sel_oh[pending_engine_id] = 1'b1;
        end

        for (i = 0; i < NUM_ENGINES; i = i + 1) begin
            eng_load_valid[i]       = pending_loads[i] && eng_load_ready[i];
            eng_start_pulse[i]      = start_accept && start_payload[i];
            eng_sum_clear[i]        = start_payload[4+i];
            eng_compute_bank_sel[i] = start_payload[8+i];
            eng_result_req_valid[i] = result_req_valid && (~result_pending) && result_req_sel_oh[i];
            eng_result_rsp_ready[i] = result_rsp_ready && result_pending_sel_oh[i];
        end

        result_rsp_valid   = 1'b0;
        result_rsp_payload = 64'd0;
        if (result_pending && (pending_engine_id < NUM_ENGINES)) begin
            result_rsp_valid   = eng_result_rsp_valid[pending_engine_id];
            result_rsp_payload = eng_result_rsp_data[pending_engine_id];
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            result_pending    <= 1'b0;
            pending_engine_id <= 2'd0;
        end else begin
            if (result_req_accept) begin
                result_pending    <= 1'b1;
                pending_engine_id <= result_engine_id;
            end
            if (result_rsp_valid && result_rsp_ready) begin
                result_pending <= 1'b0;
            end
        end
    end

    genvar g;
    generate
        for (g = 0; g < NUM_ENGINES; g = g + 1) begin : gen_eng
            wire [COMMAND_W-1:0] local_cmd = load_commands[g*COMMAND_W +: COMMAND_W];
            attention_score_engine #(
                .TILE_M(TILE_M),
                .TILE_N(TILE_N),
                .TILE_K(TILE_K),
                .OPERAND_W(OPERAND_W),
                .ACCUM_W(ACCUM_W),
                .LOAD_BUS_W(LOAD_BUS_W),
                .OPERAND_BUFFERS(OPERAND_BUFFERS),
                .MAC_PIPE_STAGES(MAC_PIPE_STAGES)
            ) u_engine (
                .clk              (clk),
                .rst              (rst),
                .load_valid       (eng_load_valid[g]),
                .load_ready       (eng_load_ready[g]),
                .load_operand_sel (local_cmd[LOAD_BUS_W+17]),
                .load_bank_sel    (local_cmd[LOAD_BUS_W+16]),
                .load_group_idx   (local_cmd[LOAD_BUS_W+11 +: 5]),
                .load_k_addr      (local_cmd[LOAD_BUS_W +: K_ADDR_W]),
                .load_data        (local_cmd[0 +: LOAD_BUS_W]),
                .start_pulse      (eng_start_pulse[g]),
                .sum_clear        (eng_sum_clear[g]),
                .compute_bank_sel (eng_compute_bank_sel[g]),
                .result_req_valid (eng_result_req_valid[g]),
                .result_req_ready (eng_result_req_ready[g]),
                .result_req_row   (result_row_idx),
                .result_req_col   (result_col_idx),
                .result_rsp_valid (eng_result_rsp_valid[g]),
                .result_rsp_ready (eng_result_rsp_ready[g]),
                .result_rsp_data  (eng_result_rsp_data[g]),
                .busy             (engine_busy[g]),
                .done             (engine_done[g]),
                .error            (sticky_error[g])
            );
        end
    endgenerate

endmodule
