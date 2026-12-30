module b0002_04_stereo_top #(
    parameter int ENGINE_COUNT       = 2,
    parameter int ROWS               = 40,
    parameter int COLS               = 56,
    parameter int K                  = 96,
    parameter int LANES_PER_LOAD     = 32,
    parameter int A_BANKS            = 1,
    parameter int B_BANKS            = 1,
    parameter int READ_RESP_LATENCY  = 2
) (
    input  logic                    clk,
    input  logic                    rst,

    input  logic                    load_cmd_valid,
    output logic                    load_cmd_ready,
    input  logic [31:0]             load_cmd_payload,

    input  logic                    load_data_valid,
    output logic                    load_data_ready,
    input  logic [511:0]            load_data_payload,

    input  logic                    start_cmd_valid,
    output logic                    start_cmd_ready,
    input  logic [31:0]             start_cmd_payload,

    input  logic                    result_req_valid,
    output logic                    result_req_ready,
    input  logic [31:0]             result_req_payload,

    output logic                    result_rsp_valid,
    input  logic                    result_rsp_ready,
    output logic [63:0]             result_rsp_payload,

    output logic [ENGINE_COUNT-1:0] engine_busy,
    output logic [ENGINE_COUNT-1:0] engine_done,
    output logic                    error_sticky
);

    localparam int ENGINE_ID_W = (ENGINE_COUNT <= 1) ? 1 : $clog2(ENGINE_COUNT);

    logic [ENGINE_COUNT-1:0] eng_ld_valid;
    logic [ENGINE_COUNT-1:0] eng_start_pulse;
    logic [ENGINE_COUNT-1:0] eng_clear_accum;
    logic [ENGINE_COUNT-1:0] eng_a_bank_sel;
    logic [ENGINE_COUNT-1:0] eng_b_bank_sel;

    logic [ENGINE_COUNT-1:0] eng_illegal_cmd;

    logic [ENGINE_COUNT-1:0] eng_rd_req_valid;
    logic [ENGINE_COUNT-1:0] eng_rd_req_ready;
    logic [5:0]              eng_rd_req_row [0:ENGINE_COUNT-1];
    logic [5:0]              eng_rd_req_col [0:ENGINE_COUNT-1];
    logic [ENGINE_COUNT-1:0] eng_rd_rsp_valid;
    logic [ENGINE_COUNT-1:0] eng_rd_rsp_ready;
    logic [63:0]             eng_rd_rsp_data [0:ENGINE_COUNT-1];

    logic start_block;

    logic                    pending_rsp;
    logic [ENGINE_ID_W-1:0]  pending_engine;

    integer i;

    wire [1:0] load_engine_id = load_cmd_payload[1:0];
    wire [1:0] load_operand_sel = load_cmd_payload[3:2];
    wire [5:0] load_group_idx = load_cmd_payload[9:4];
    wire [11:0] load_k_addr = load_cmd_payload[21:10];

    wire [1:0] start_mask = start_cmd_payload[1:0];
    wire [1:0] clear_mask = start_cmd_payload[3:2];
    wire [1:0] a_bank_sel_bits = start_cmd_payload[5:4];
    wire [1:0] b_bank_sel_bits = start_cmd_payload[7:6];

    wire [1:0] req_engine_id = result_req_payload[1:0];
    wire [5:0] req_row_idx = result_req_payload[7:2];
    wire [5:0] req_col_idx = result_req_payload[13:8];

    wire load_engine_valid = (load_engine_id < ENGINE_COUNT);
    wire load_target_idle  = load_engine_valid ? (~engine_busy[load_engine_id]) : 1'b1;
    wire load_can_accept   = (~rst) & load_target_idle;
    wire load_accept       = load_cmd_valid & load_data_valid & load_can_accept;

    assign load_cmd_ready  = load_can_accept & load_data_valid;
    assign load_data_ready = load_can_accept & load_cmd_valid;

    assign start_cmd_ready = (~rst) & (~start_block);
    wire start_accept = start_cmd_valid & start_cmd_ready;

    assign result_req_ready = (~rst) & (~pending_rsp);
    wire result_req_accept = result_req_valid & result_req_ready;

    always_comb begin
        result_rsp_valid = 1'b0;
        result_rsp_payload = 64'd0;
        for (int e = 0; e < ENGINE_COUNT; e++) begin
            eng_rd_rsp_ready[e] = 1'b0;
        end
        if (pending_rsp) begin
            result_rsp_valid = eng_rd_rsp_valid[pending_engine];
            result_rsp_payload = eng_rd_rsp_data[pending_engine];
            eng_rd_rsp_ready[pending_engine] = result_rsp_ready;
        end
    end

    genvar ge;
    generate
        for (ge = 0; ge < ENGINE_COUNT; ge++) begin : g_eng
            gemm_engine #(
                .ROWS(ROWS),
                .COLS(COLS),
                .K(K),
                .LANES_PER_LOAD(LANES_PER_LOAD),
                .A_BANKS(A_BANKS),
                .B_BANKS(B_BANKS),
                .READ_RESP_LATENCY(READ_RESP_LATENCY)
            ) u_engine (
                .clk(clk),
                .rst(rst),
                .ld_valid(eng_ld_valid[ge]),
                .ld_operand_sel(load_operand_sel),
                .ld_group_idx(load_group_idx),
                .ld_k_addr(load_k_addr),
                .ld_data_512(load_data_payload),
                .start_pulse(eng_start_pulse[ge]),
                .clear_accum(eng_clear_accum[ge]),
                .a_bank_sel(eng_a_bank_sel[ge]),
                .b_bank_sel(eng_b_bank_sel[ge]),
                .busy(engine_busy[ge]),
                .done(engine_done[ge]),
                .illegal_cmd(eng_illegal_cmd[ge]),
                .rd_req_valid(eng_rd_req_valid[ge]),
                .rd_req_ready(eng_rd_req_ready[ge]),
                .rd_req_row(eng_rd_req_row[ge]),
                .rd_req_col(eng_rd_req_col[ge]),
                .rd_rsp_valid(eng_rd_rsp_valid[ge]),
                .rd_rsp_ready(eng_rd_rsp_ready[ge]),
                .rd_rsp_data(eng_rd_rsp_data[ge])
            );
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            error_sticky   <= 1'b0;
            start_block    <= 1'b0;
            pending_rsp    <= 1'b0;
            pending_engine <= '0;
            for (i = 0; i < ENGINE_COUNT; i++) begin
                eng_ld_valid[i]     <= 1'b0;
                eng_start_pulse[i]  <= 1'b0;
                eng_clear_accum[i]  <= 1'b0;
                eng_a_bank_sel[i]   <= 1'b0;
                eng_b_bank_sel[i]   <= 1'b0;
                eng_rd_req_valid[i] <= 1'b0;
                eng_rd_req_row[i]   <= '0;
                eng_rd_req_col[i]   <= '0;
            end
        end else begin
            start_block <= 1'b0;

            for (i = 0; i < ENGINE_COUNT; i++) begin
                eng_ld_valid[i]     <= 1'b0;
                eng_start_pulse[i]  <= 1'b0;
                eng_clear_accum[i]  <= 1'b0;
                eng_a_bank_sel[i]   <= 1'b0;
                eng_b_bank_sel[i]   <= 1'b0;
                eng_rd_req_valid[i] <= 1'b0;
            end

            for (i = 0; i < ENGINE_COUNT; i++) begin
                if (eng_illegal_cmd[i]) error_sticky <= 1'b1;
            end

            if (load_cmd_valid && load_data_valid && !load_can_accept && load_engine_valid) begin
                error_sticky <= 1'b1;
            end

            if (load_accept) begin
                if (!load_engine_valid) begin
                    error_sticky <= 1'b1;
                end else begin
                    eng_ld_valid[load_engine_id] <= 1'b1;
                end
            end

            if (start_accept) begin
                logic legal_start;
                legal_start = 1'b1;

                if (start_mask == 2'b00) begin
                    legal_start = 1'b0;
                end

                for (i = 0; i < ENGINE_COUNT; i++) begin
                    if (start_mask[i] && engine_busy[i]) begin
                        legal_start = 1'b0;
                    end
                    if ((A_BANKS == 1) && start_mask[i] && a_bank_sel_bits[i]) begin
                        legal_start = 1'b0;
                    end
                    if ((B_BANKS == 1) && start_mask[i] && b_bank_sel_bits[i]) begin
                        legal_start = 1'b0;
                    end
                end

                if (!legal_start) begin
                    error_sticky <= 1'b1;
                end else begin
                    for (i = 0; i < ENGINE_COUNT; i++) begin
                        if (start_mask[i]) begin
                            eng_start_pulse[i] <= 1'b1;
                            eng_clear_accum[i] <= clear_mask[i];
                            eng_a_bank_sel[i]  <= a_bank_sel_bits[i];
                            eng_b_bank_sel[i]  <= b_bank_sel_bits[i];
                        end
                    end
                end
                start_block <= 1'b1;
            end

            if (result_req_accept) begin
                if (req_engine_id >= ENGINE_COUNT) begin
                    error_sticky <= 1'b1;
                end else if ((req_row_idx >= ROWS) || (req_col_idx >= COLS)) begin
                    error_sticky <= 1'b1;
                end else if (engine_busy[req_engine_id] || !engine_done[req_engine_id]) begin
                    error_sticky <= 1'b1;
                end else begin
                    eng_rd_req_valid[req_engine_id] <= 1'b1;
                    eng_rd_req_row[req_engine_id]   <= req_row_idx;
                    eng_rd_req_col[req_engine_id]   <= req_col_idx;
                    pending_rsp                     <= 1'b1;
                    pending_engine                  <= req_engine_id[ENGINE_ID_W-1:0];
                end
            end

            if (pending_rsp && result_rsp_valid && result_rsp_ready) begin
                pending_rsp <= 1'b0;
            end
        end
    end

endmodule
