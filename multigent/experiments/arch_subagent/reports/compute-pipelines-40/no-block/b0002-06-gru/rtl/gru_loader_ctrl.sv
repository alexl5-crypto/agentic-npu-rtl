module gru_loader_ctrl #(
    parameter int ENGINE_COUNT = 3,
    parameter int ROWS = 96,
    parameter int K_WORDS = 64,
    parameter int LOAD_CTRL_W = 32
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    load_ctrl_valid,
    output logic                    load_ctrl_ready,
    input  logic [LOAD_CTRL_W-1:0]  load_ctrl_payload,
    input  logic                    load_data_valid,
    output logic                    load_data_ready,
    input  logic [511:0]            load_data_payload,
    input  logic [ENGINE_COUNT-1:0] engine_busy,
    output logic [ENGINE_COUNT-1:0] wr_fire,
    output logic [1:0]              wr_operand_kind,
    output logic [6:0]              wr_row_idx,
    output logic [5:0]              wr_word_addr,
    output logic [255:0]            wr_data_256,
    output logic [ENGINE_COUNT-1:0] load_error
);

    localparam int ENG_ID_W = (ENGINE_COUNT <= 1) ? 1 : $clog2(ENGINE_COUNT);

    logic [1:0]              engine_id_raw;
    logic [ENG_ID_W-1:0]     engine_id_idx;
    logic [1:0]              operand_kind;
    logic [6:0]              group_id;
    logic [5:0]              word_addr;

    logic eng_valid;
    logic idle_ok;
    logic kind_valid;
    logic range_valid;
    logic writable;
    logic accept_pair;

    assign engine_id_raw = load_ctrl_payload[1:0];
    assign engine_id_idx = engine_id_raw[ENG_ID_W-1:0];
    assign operand_kind  = load_ctrl_payload[3:2];
    assign group_id      = load_ctrl_payload[10:4];
    assign word_addr     = load_ctrl_payload[16:11];

    assign eng_valid   = (engine_id_raw < ENGINE_COUNT);
    assign idle_ok     = eng_valid ? !engine_busy[engine_id_idx] : 1'b0;
    assign kind_valid  = (operand_kind == 2'd0) || (operand_kind == 2'd1);

    always_comb begin
        range_valid = 1'b0;
        if (operand_kind == 2'd0) begin
            range_valid = (group_id == 7'd0) && (word_addr < K_WORDS);
        end else if (operand_kind == 2'd1) begin
            range_valid = (group_id < ROWS) && (word_addr < K_WORDS);
        end
    end

    assign writable = eng_valid && idle_ok && kind_valid && range_valid;

    assign load_ctrl_ready = load_data_valid && writable;
    assign load_data_ready = load_ctrl_ready;
    assign accept_pair     = load_ctrl_valid && load_data_valid && writable;

    always_comb begin
        wr_fire = '0;
        if (accept_pair) begin
            wr_fire[engine_id_idx] = 1'b1;
        end
    end

    assign wr_operand_kind = operand_kind;
    assign wr_row_idx      = group_id;
    assign wr_word_addr    = word_addr;
    assign wr_data_256     = load_data_payload[255:0];

    always_comb begin
        load_error = '0;
        if (load_ctrl_valid && load_data_valid && eng_valid) begin
            if (!idle_ok || !kind_valid || !range_valid) begin
                load_error[engine_id_idx] = 1'b1;
            end
        end
    end

endmodule
