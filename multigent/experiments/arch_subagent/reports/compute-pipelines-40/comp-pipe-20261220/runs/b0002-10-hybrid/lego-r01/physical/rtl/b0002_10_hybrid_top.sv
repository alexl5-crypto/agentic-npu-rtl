module b0002_10_hybrid_top #(
    parameter int GEMM_ENGINE_COUNT = 2,
    parameter int GEMV_ENGINE_COUNT = 1,
    parameter int GEMM_ROWS = 32,
    parameter int GEMM_COLS = 48,
    parameter int GEMM_K = 96,
    parameter int GEMM_BANKS = 1,
    parameter int GEMV_ROWS = 128,
    parameter int GEMV_LANES = 8,
    parameter int GEMV_K = 1024,
    parameter int K_MAX_SUPPORTED = 2048,
    parameter int LOAD_DATA_W = 512,
    parameter int CMD_W = 64,
    parameter int READ_RSP_W = 64
) (
    input  logic                 clk,
    input  logic                 rst,
    input  logic                 load_cmd_valid,
    output logic                 load_cmd_ready,
    input  logic [CMD_W-1:0]     load_cmd_payload,
    input  logic                 load_data_valid,
    output logic                 load_data_ready,
    input  logic [LOAD_DATA_W-1:0] load_data_payload,
    input  logic                 start_cmd_valid,
    output logic                 start_cmd_ready,
    input  logic [CMD_W-1:0]     start_cmd_payload,
    input  logic                 read_req_valid,
    output logic                 read_req_ready,
    input  logic [CMD_W-1:0]     read_req_payload,
    output logic                 read_rsp_valid,
    input  logic                 read_rsp_ready,
    output logic [READ_RSP_W-1:0] read_rsp_payload,
    output logic [2:0]           busy_vec,
    output logic [2:0]           done_vec,
    output logic [2:0]           error_vec
);
    localparam int GEMM_BANK_W = (GEMM_BANKS > 1) ? $clog2(GEMM_BANKS) : 1;
    localparam int GEMM_ROW_W  = (GEMM_ROWS  > 1) ? $clog2(GEMM_ROWS)  : 1;
    localparam int GEMM_COL_W  = (GEMM_COLS  > 1) ? $clog2(GEMM_COLS)  : 1;
    localparam int GEMV_ROW_W  = (GEMV_ROWS  > 1) ? $clog2(GEMV_ROWS)  : 1;
    localparam int GEMM_ADDR_W = (K_MAX_SUPPORTED > 1) ? $clog2(K_MAX_SUPPORTED) : 1;
    localparam int GEMV_ADDR_W = ((K_MAX_SUPPORTED/GEMV_LANES) > 1) ? $clog2(K_MAX_SUPPORTED/GEMV_LANES) : 1;

    localparam logic [2:0] RD_IDLE            = 3'd0;
    localparam logic [2:0] RD_WAIT_SINGLE     = 3'd1;
    localparam logic [2:0] RD_PAIR_ISSUE2     = 3'd2;
    localparam logic [2:0] RD_PAIR_WAIT_FIRST = 3'd3;
    localparam logic [2:0] RD_PAIR_WAIT_SECOND= 3'd4;

    logic [GEMM_ENGINE_COUNT-1:0] gemm_busy, gemm_done_pulse, gemm_error;
    logic [GEMM_ENGINE_COUNT-1:0] gemm_start_pulse;
    logic [GEMM_ENGINE_COUNT-1:0] gemm_clear_accum;
    logic [GEMM_BANK_W-1:0]       gemm_start_bank_sel [0:GEMM_ENGINE_COUNT-1];
    logic signed [47:0]           gemm_read_data [0:GEMM_ENGINE_COUNT-1];
    logic                         gemm_read_data_valid [0:GEMM_ENGINE_COUNT-1];
    logic [GEMM_ENGINE_COUNT-1:0] gemm_read_issue;

    logic gemv_busy, gemv_done_pulse, gemv_error, gemv_start_pulse, gemv_clear_accum;
    logic signed [47:0] gemv_read_data;
    logic gemv_read_data_valid;
    logic gemv_read_issue;
    logic [GEMV_ROW_W-1:0] gemv_read_row_sel;

    logic [2:0] load_busy_error_sticky;

    logic [CMD_W-1:0] read_req_reg;
    logic [2:0] read_state;
    logic signed [47:0] read_first_val;
    logic read_first_done_ok;

    logic read_rsp_valid_r;
    logic [READ_RSP_W-1:0] read_rsp_payload_r;

    logic [GEMM_ENGINE_COUNT-1:0] gemm_done_latched;
    logic gemv_done_latched;

    wire load_engine_kind = load_cmd_payload[0];
    wire [1:0] load_engine_idx = load_cmd_payload[2:1];
    wire load_operand_sel = load_cmd_payload[3];
    wire [GEMM_BANK_W-1:0] load_bank_sel = load_cmd_payload[4 +: GEMM_BANK_W];
    wire [6:0] load_group_idx = load_cmd_payload[11:5];
    wire [GEMM_ADDR_W-1:0] load_addr_k = load_cmd_payload[GEMM_ADDR_W+11:12];
    wire [GEMV_ADDR_W-1:0] load_addr_step = load_cmd_payload[GEMV_ADDR_W+11:12];

    logic load_target_valid, load_target_busy;
    always_comb begin
        load_target_valid = 1'b0;
        load_target_busy  = 1'b0;
        if (load_engine_kind == 1'b0) begin
            if (load_engine_idx < GEMM_ENGINE_COUNT) begin
                load_target_valid = 1'b1;
                load_target_busy  = gemm_busy[load_engine_idx];
            end
        end else begin
            if (load_engine_idx == 2'd0 && GEMV_ENGINE_COUNT == 1) begin
                load_target_valid = 1'b1;
                load_target_busy  = gemv_busy;
            end
        end
    end

    wire load_pair_present = load_cmd_valid && load_data_valid;
    wire load_can_accept = load_target_valid && !load_target_busy;
    wire load_fire = load_pair_present && load_can_accept;

    assign load_cmd_ready  = load_data_valid && load_can_accept;
    assign load_data_ready = load_cmd_valid && load_can_accept;

    logic start_dispatch_busy;
    assign start_cmd_ready = !start_dispatch_busy;
    wire start_fire = start_cmd_valid && start_cmd_ready;

    genvar gi;
    generate
        for (gi = 0; gi < GEMM_ENGINE_COUNT; gi++) begin : G_GEMM
            wire load_to_this = load_fire && (load_engine_kind == 1'b0) && (load_engine_idx == gi[1:0]);
            wire start_to_this = start_fire && start_cmd_payload[gi];

            assign gemm_start_pulse[gi] = start_to_this;
            assign gemm_clear_accum[gi] = start_fire && start_cmd_payload[5+gi];
            assign gemm_start_bank_sel[gi] = (GEMM_BANKS > 1) ? start_cmd_payload[3+gi +: GEMM_BANK_W] : '0;

            cp_p4_hybrid_gemm #(
                .GEMM_ROWS(GEMM_ROWS),
                .GEMM_COLS(GEMM_COLS),
                .GEMM_K(GEMM_K),
                .GEMM_BANKS(GEMM_BANKS),
                .K_MAX_SUPPORTED(K_MAX_SUPPORTED)
            ) u_gemm_engine (
                .clk(clk),
                .rst(rst),
                .load_valid(load_to_this),
                .load_operand_sel(load_operand_sel),
                .load_bank_sel(load_bank_sel),
                .load_group_idx(load_group_idx),
                .load_addr_k(load_addr_k),
                .load_data_word(load_data_payload),
                .start_pulse(gemm_start_pulse[gi]),
                .start_bank_sel(gemm_start_bank_sel[gi]),
                .clear_accum(gemm_clear_accum[gi]),
                .read_req_valid(gemm_read_issue[gi]),
                .read_row_idx(read_req_reg[11:5]),
                .read_col_idx(read_req_reg[18:12]),
                .read_data_s48(gemm_read_data[gi]),
                .read_data_valid(gemm_read_data_valid[gi]),
                .busy(gemm_busy[gi]),
                .done_pulse(gemm_done_pulse[gi]),
                .error_sticky(gemm_error[gi])
            );
        end
    endgenerate

    cp_p4_hybrid_gemv #(
        .GEMV_ROWS(GEMV_ROWS),
        .GEMV_LANES(GEMV_LANES),
        .GEMV_K(GEMV_K),
        .K_MAX_SUPPORTED(K_MAX_SUPPORTED)
    ) u_gemv_engine (
        .clk(clk),
        .rst(rst),
        .load_valid(load_fire && (load_engine_kind == 1'b1) && (load_engine_idx == 2'd0)),
        .load_operand_sel(load_operand_sel),
        .load_row_idx(load_group_idx[GEMV_ROW_W-1:0]),
        .load_addr_step(load_addr_step),
        .load_data_word(load_data_payload),
        .start_pulse(start_fire && start_cmd_payload[2]),
        .clear_accum(start_fire && start_cmd_payload[7]),
        .read_req_valid(gemv_read_issue),
        .read_row_idx(gemv_read_row_sel),
        .read_data_s48(gemv_read_data),
        .read_data_valid(gemv_read_data_valid),
        .busy(gemv_busy),
        .done_pulse(gemv_done_pulse),
        .error_sticky(gemv_error)
    );

    integer i;
    logic signed [47:0] sel_gemm_data;
    logic sel_gemm_valid;
    always_comb begin
        sel_gemm_data = '0;
        sel_gemm_valid = 1'b0;
        for (i = 0; i < GEMM_ENGINE_COUNT; i++) begin
            if (read_req_reg[2:1] == i[1:0]) begin
                sel_gemm_data = gemm_read_data[i];
                sel_gemm_valid = gemm_read_data_valid[i];
            end
        end
    end

    wire read_req_fire = read_req_valid && read_req_ready;

    always_ff @(posedge clk) begin
        if (rst) begin
            start_dispatch_busy <= 1'b0;
            load_busy_error_sticky <= 3'b000;
            read_state <= RD_IDLE;
            read_req_reg <= '0;
            read_first_val <= '0;
            read_first_done_ok <= 1'b0;
            gemm_read_issue <= '0;
            gemv_read_issue <= 1'b0;
            gemv_read_row_sel <= '0;
            read_rsp_valid_r <= 1'b0;
            read_rsp_payload_r <= '0;
            gemm_done_latched <= '0;
            gemv_done_latched <= 1'b0;
        end else begin
            start_dispatch_busy <= start_fire;
            gemm_read_issue <= '0;
            gemv_read_issue <= 1'b0;

            for (i = 0; i < GEMM_ENGINE_COUNT; i++) begin
                if (gemm_done_pulse[i]) gemm_done_latched[i] <= 1'b1;
                if (gemm_start_pulse[i]) gemm_done_latched[i] <= 1'b0;
            end
            if (gemv_done_pulse) gemv_done_latched <= 1'b1;
            if (start_fire && start_cmd_payload[2]) gemv_done_latched <= 1'b0;

            if (((read_state == RD_WAIT_SINGLE) && ((|gemm_read_issue) || gemv_read_issue)) ||
                ((read_state == RD_PAIR_ISSUE2) && gemv_read_issue)) begin
                if (read_req_reg[0] == 1'b0) begin
                    read_first_done_ok <= gemm_done_latched[read_req_reg[2:1]];
                end else begin
                    read_first_done_ok <= gemv_done_latched;
                end
            end

            if (load_pair_present && load_target_valid && load_target_busy) begin
                if (load_engine_kind == 1'b0 && load_engine_idx < 2) load_busy_error_sticky[load_engine_idx] <= 1'b1;
                if (load_engine_kind == 1'b1) load_busy_error_sticky[2] <= 1'b1;
            end

            if (read_rsp_valid_r && read_rsp_ready) begin
                read_rsp_valid_r <= 1'b0;
            end

            case (read_state)
                RD_IDLE: begin
                    if (!read_rsp_valid_r && read_req_fire) begin
                        logic req_ok;
                        req_ok = 1'b0;
                        read_req_reg <= read_req_payload;

                        if (read_req_payload[0] == 1'b0) begin
                            if ((read_req_payload[2:1] < GEMM_ENGINE_COUNT) && (read_req_payload[4:3] == 2'b00)) begin
                                gemm_read_issue[read_req_payload[2:1]] <= 1'b1;
                                read_state <= RD_WAIT_SINGLE;
                                req_ok = 1'b1;
                            end
                        end else begin
                            if ((read_req_payload[2:1] == 2'd0) && (read_req_payload[4:3] == 2'b00)) begin
                                gemv_read_row_sel <= read_req_payload[11:5];
                                gemv_read_issue <= 1'b1;
                                read_state <= RD_WAIT_SINGLE;
                                req_ok = 1'b1;
                            end else if ((read_req_payload[2:1] == 2'd0) &&
                                           ((read_req_payload[4:3] == 2'b01) || (read_req_payload[4:3] == 2'b10))) begin
                                gemv_read_row_sel <= read_req_payload[11:5];
                                gemv_read_issue <= 1'b1;
                                read_state <= RD_PAIR_ISSUE2;
                                req_ok = 1'b1;
                            end
                        end

                        if (!req_ok) begin
                            read_rsp_payload_r <= {1'b1, 63'd0};
                            read_rsp_valid_r <= 1'b1;
                            read_state <= RD_IDLE;
                        end
                    end
                end

                RD_WAIT_SINGLE: begin
                    if (read_req_reg[0] == 1'b0) begin
                        if (sel_gemm_valid) begin
                            logic signed [48:0] d49;
                            logic err;
                            d49 = {sel_gemm_data[47], sel_gemm_data};
                            err = !read_first_done_ok;
                            read_rsp_payload_r <= {err, {14{d49[48]}}, d49};
                            read_rsp_valid_r <= 1'b1;
                            read_state <= RD_IDLE;
                        end
                    end else begin
                        if (gemv_read_data_valid) begin
                            logic signed [48:0] d49;
                            logic err;
                            d49 = {gemv_read_data[47], gemv_read_data};
                            err = !read_first_done_ok;
                            read_rsp_payload_r <= {err, {14{d49[48]}}, d49};
                            read_rsp_valid_r <= 1'b1;
                            read_state <= RD_IDLE;
                        end
                    end
                end

                RD_PAIR_ISSUE2: begin
                    gemv_read_row_sel <= read_req_reg[18:12];
                    gemv_read_issue <= 1'b1;
                    if (gemv_read_data_valid) begin
                        read_first_val <= gemv_read_data;
                        read_state <= RD_PAIR_WAIT_SECOND;
                    end else begin
                        read_state <= RD_PAIR_WAIT_FIRST;
                    end
                end

                RD_PAIR_WAIT_FIRST: begin
                    if (gemv_read_data_valid) begin
                        read_first_val <= gemv_read_data;
                        read_state <= RD_PAIR_WAIT_SECOND;
                    end
                end

                RD_PAIR_WAIT_SECOND: begin
                    if (gemv_read_data_valid) begin
                        logic signed [48:0] a49;
                        logic signed [48:0] b49;
                        logic signed [48:0] d49;
                        logic err;
                        a49 = {read_first_val[47], read_first_val};
                        b49 = {gemv_read_data[47], gemv_read_data};
                        if (read_req_reg[4:3] == 2'b01) d49 = a49 + b49;
                        else d49 = a49 - b49;
                        err = !read_first_done_ok;
                        read_rsp_payload_r <= {err, {14{d49[48]}}, d49};
                        read_rsp_valid_r <= 1'b1;
                        read_state <= RD_IDLE;
                    end
                end

                default: begin
                    read_state <= RD_IDLE;
                end
            endcase
        end
    end

    assign read_req_ready   = (!rst) && (read_state == RD_IDLE) && (!read_rsp_valid_r);
    assign read_rsp_valid   = read_rsp_valid_r;
    assign read_rsp_payload = read_rsp_payload_r;

    always_comb begin
        busy_vec = 3'b000;
        done_vec = 3'b000;
        error_vec = 3'b000;

        if (GEMM_ENGINE_COUNT > 0) begin
            busy_vec[0] = gemm_busy[0];
            done_vec[0] = gemm_done_pulse[0];
            error_vec[0] = gemm_error[0] | load_busy_error_sticky[0];
        end
        if (GEMM_ENGINE_COUNT > 1) begin
            busy_vec[1] = gemm_busy[1];
            done_vec[1] = gemm_done_pulse[1];
            error_vec[1] = gemm_error[1] | load_busy_error_sticky[1];
        end

        busy_vec[2] = gemv_busy;
        done_vec[2] = gemv_done_pulse;
        error_vec[2] = gemv_error | load_busy_error_sticky[2];
    end

endmodule
