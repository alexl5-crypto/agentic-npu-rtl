module b0001_03_gated_ffn_top_candidate #(
    parameter int ENGINE_COUNT  = 2,
    parameter int GEMM_ROWS     = 32,
    parameter int GEMM_COLS     = 64,
    parameter int GEMM_K        = 64,
    parameter int OPERAND_BANKS = 1,
    parameter int LOAD_DATA_W   = 512,
    parameter int ACC_W         = 48
) (
    input  logic                        clk,
    input  logic                        rst,
    input  logic                        cmd_valid,
    output logic                        cmd_ready,
    input  logic [LOAD_DATA_W-1:0]      cmd_data,
    input  logic [1:0]                  cmd_opcode,
    input  logic                        cmd_engine,
    input  logic                        cmd_operand,
    input  logic [0:0]                  cmd_bank,
    input  logic                        cmd_group,
    input  logic [$clog2(GEMM_K)-1:0]   cmd_addr,
    input  logic [$clog2(GEMM_ROWS)-1:0] cmd_row,
    input  logic [$clog2(GEMM_COLS)-1:0] cmd_col,
    input  logic [ENGINE_COUNT-1:0]     cmd_start_mask,
    input  logic [ENGINE_COUNT-1:0]     cmd_clear_mask,
    output logic                        rsp_valid,
    input  logic                        rsp_ready,
    output logic [63:0]                 rsp_data,
    output logic [ENGINE_COUNT-1:0]     busy_mask,
    output logic [ENGINE_COUNT-1:0]     done_pulse_mask,
    output logic                        error_flag,
    input  logic [ENGINE_COUNT-1:0]     cmd_start_bank_a_mask,
    input  logic [ENGINE_COUNT-1:0]     cmd_start_bank_b_mask
);

    localparam int BANK_W = 1;

    logic [ENGINE_COUNT-1:0] eng_busy, eng_done;
    logic [ENGINE_COUNT-1:0] eng_read_valid;
    logic signed [ACC_W-1:0] eng_read_data [0:ENGINE_COUNT-1];

    logic [ENGINE_COUNT-1:0] result_valid_mask;
    logic                    read_inflight;

    logic                    rsp_valid_q;
    logic [63:0]             rsp_data_q;
    logic                    error_q;

    logic load_ready, start_ready, read_ready;
    logic load_meta_legal, start_meta_legal, read_meta_legal;

    logic cmd_fire;
    logic load_fire, start_fire, read_fire;

    logic [ENGINE_COUNT-1:0] start_pulse;
    logic [ENGINE_COUNT-1:0] clear_pulse;
    logic [ENGINE_COUNT-1:0] load_pulse;
    logic [ENGINE_COUNT-1:0] read_pulse;

    logic                    any_read_valid;
    logic signed [ACC_W-1:0] read_data_mux;

    integer i;

    always_comb begin
        load_ready  = !eng_busy[cmd_engine];
        start_ready = ((cmd_start_mask & eng_busy) == '0);
        read_ready  = (!rsp_valid_q) && (!read_inflight) && (!eng_busy[cmd_engine]) && result_valid_mask[cmd_engine];

        load_meta_legal  = ((OPERAND_BANKS != 1) || (cmd_bank == 1'b0)) &&
                           ((cmd_operand == 1'b0) ? (cmd_group == 1'b0) : 1'b1) &&
                           (cmd_addr < GEMM_K);

        start_meta_legal = ((OPERAND_BANKS != 1) ||
                           ((cmd_start_bank_a_mask == '0) && (cmd_start_bank_b_mask == '0)));

        read_meta_legal  = (cmd_row < GEMM_ROWS) && (cmd_col < GEMM_COLS);

        cmd_ready = 1'b0;
        if (!rst) begin
            unique case (cmd_opcode)
                2'b00: cmd_ready = load_ready;
                2'b01: cmd_ready = start_ready;
                2'b10: cmd_ready = read_ready;
                default: cmd_ready = 1'b1;
            endcase
        end

        cmd_fire   = cmd_valid && cmd_ready;
        load_fire  = cmd_fire && (cmd_opcode == 2'b00) && load_meta_legal;
        start_fire = cmd_fire && (cmd_opcode == 2'b01) && start_meta_legal;
        read_fire  = cmd_fire && (cmd_opcode == 2'b10) && read_meta_legal;

        start_pulse = '0;
        clear_pulse = '0;
        load_pulse  = '0;
        read_pulse  = '0;

        if (load_fire) load_pulse[cmd_engine] = 1'b1;
        if (read_fire) read_pulse[cmd_engine] = 1'b1;

        if (start_fire) begin
            for (int e = 0; e < ENGINE_COUNT; e++) begin
                if (cmd_start_mask[e]) begin
                    start_pulse[e] = 1'b1;
                    clear_pulse[e] = cmd_clear_mask[e];
                end
            end
        end

        any_read_valid = 1'b0;
        read_data_mux  = '0;
        for (int e2 = 0; e2 < ENGINE_COUNT; e2++) begin
            if (eng_read_valid[e2]) begin
                any_read_valid = 1'b1;
                read_data_mux  = eng_read_data[e2];
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            rsp_valid_q       <= 1'b0;
            rsp_data_q        <= 64'd0;
            error_q           <= 1'b0;
            result_valid_mask <= '0;
            read_inflight     <= 1'b0;
        end else begin
            if (rsp_valid_q && rsp_ready) rsp_valid_q <= 1'b0;

            for (i = 0; i < ENGINE_COUNT; i++) begin
                if (eng_done[i]) result_valid_mask[i] <= 1'b1;
                if (start_pulse[i] && clear_pulse[i]) result_valid_mask[i] <= 1'b0;
            end

            if (read_fire) read_inflight <= 1'b1;

            if (any_read_valid) begin
                rsp_valid_q   <= 1'b1;
                rsp_data_q    <= {{(64-ACC_W){read_data_mux[ACC_W-1]}}, read_data_mux};
                read_inflight <= 1'b0;
            end

            if (cmd_valid && (cmd_opcode == 2'b00) && !cmd_ready) error_q <= 1'b1;
            if (cmd_valid && (cmd_opcode == 2'b01) && !cmd_ready) error_q <= 1'b1;

            if (cmd_fire) begin
                unique case (cmd_opcode)
                    2'b00: if (!load_meta_legal)  error_q <= 1'b1;
                    2'b01: if (!start_meta_legal) error_q <= 1'b1;
                    2'b10: if (!read_meta_legal)  error_q <= 1'b1;
                    default: error_q <= 1'b1;
                endcase
            end
        end
    end

    genvar g;
    generate
        for (g = 0; g < ENGINE_COUNT; g++) begin : GEN_ENG
            gemm_engine_candidate #(
                .GEMM_ROWS(GEMM_ROWS),
                .GEMM_COLS(GEMM_COLS),
                .GEMM_K(GEMM_K),
                .OPERAND_BANKS(OPERAND_BANKS),
                .ACC_W(ACC_W)
            ) u_engine (
                .clk(clk),
                .rst(rst),
                .load_valid(load_pulse[g]),
                .load_operand(cmd_operand),
                .load_bank(cmd_bank),
                .load_group(cmd_group),
                .load_addr(cmd_addr),
                .load_data(cmd_data),
                .start(start_pulse[g]),
                .clear_sum(clear_pulse[g]),
                .busy(eng_busy[g]),
                .done_pulse(eng_done[g]),
                .read_req(read_pulse[g]),
                .read_row(cmd_row),
                .read_col(cmd_col),
                .read_data_valid(eng_read_valid[g]),
                .read_data(eng_read_data[g]),
                .start_bank_a((OPERAND_BANKS <= 1) ? 1'b0 : cmd_start_bank_a_mask[g]),
                .start_bank_b((OPERAND_BANKS <= 1) ? 1'b0 : cmd_start_bank_b_mask[g])
            );
        end
    endgenerate

    assign busy_mask       = eng_busy;
    assign done_pulse_mask = eng_done;
    assign rsp_valid       = rsp_valid_q;
    assign rsp_data        = rsp_data_q;
    assign error_flag      = error_q;

endmodule
