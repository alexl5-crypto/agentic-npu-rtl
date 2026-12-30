module b0002_08_beamforming_top #(
    parameter int NUM_ENGINES   = 4,
    parameter int ROWS          = 64,
    parameter int LANES         = 16,
    parameter int K             = 1024,
    parameter int OPERAND_BANKS = 1,
    parameter int LOAD_DATA_W   = 512,
    parameter int ACC_W         = 48,
    parameter int OUT_W         = 49
) (
    input  logic                   clk,
    input  logic                   rst,
    input  logic                   load_ctrl_valid,
    output logic                   load_ctrl_ready,
    input  logic [31:0]            load_ctrl_payload,
    input  logic                   load_data_valid,
    output logic                   load_data_ready,
    input  logic [LOAD_DATA_W-1:0] load_data_payload,
    input  logic                   start_cmd_valid,
    output logic                   start_cmd_ready,
    input  logic [31:0]            start_cmd_payload,
    input  logic                   read_cmd_valid,
    output logic                   read_cmd_ready,
    input  logic [15:0]            read_cmd_payload,
    output logic                   read_rsp_valid,
    input  logic                   read_rsp_ready,
    output logic [63:0]            read_rsp_payload,
    output logic [NUM_ENGINES-1:0] busy_vec,
    output logic [NUM_ENGINES-1:0] done_vec,
    output logic                   error_flag
);

    localparam int ROW_W  = $clog2(ROWS);
    localparam int BANK_W = (OPERAND_BANKS <= 1) ? 1 : $clog2(OPERAND_BANKS);

    logic [NUM_ENGINES-1:0] eng_busy;
    logic [NUM_ENGINES-1:0] eng_done;
    logic [NUM_ENGINES-1:0] eng_acc_valid;

    logic [NUM_ENGINES-1:0] eng_load_en;
    logic [NUM_ENGINES-1:0] eng_start;

    logic [ROW_W-1:0] eng_acc_rd_idx [0:NUM_ENGINES-1];
    logic signed [ACC_W-1:0] eng_acc_rd_data [0:NUM_ENGINES-1];

    logic [1:0] load_opcode;
    logic [1:0] load_engine_id;
    logic       load_operand_sel;
    logic [5:0] load_group_idx;
    logic [0:0] load_bank_sel;
    logic [5:0] load_addr_step;

    logic [7:0] start_opcode;
    logic [3:0] start_mask;
    logic [1:0] start_bank_raw;
    logic [0:0] start_bank_sel;

    logic [1:0] rd_kind;
    logic [1:0] rd_engine;
    logic [5:0] rd_row;

    logic load_fire;
    logic start_fire;
    logic read_fire;

    logic load_legal;
    logic start_legal;
    logic load_target_busy;
    logic start_any_selected;
    logic start_any_busy;

    logic full_job_pending;
    logic combine_active;
    logic combined_valid;
    logic [ROW_W-1:0] combine_row;

    logic signed [OUT_W-1:0] combined_real [0:ROWS-1];
    logic signed [OUT_W-1:0] combined_imag [0:ROWS-1];

    logic read_rsp_valid_r;
    logic [63:0] read_rsp_payload_r;

    logic signed [ACC_W-1:0] proj_sel;
    logic signed [OUT_W-1:0] rsp_value49;

    integer rr;

    assign load_opcode     = load_ctrl_payload[1:0];
    assign load_engine_id  = load_ctrl_payload[3:2];
    assign load_operand_sel= load_ctrl_payload[4];
    assign load_group_idx  = load_ctrl_payload[10:5];
    assign load_bank_sel   = load_ctrl_payload[11];
    assign load_addr_step  = load_ctrl_payload[17:12];

    assign start_opcode    = start_cmd_payload[7:0];
    assign start_mask      = start_cmd_payload[11:8];
    assign start_bank_raw  = start_cmd_payload[13:12];
    assign start_bank_sel  = start_cmd_payload[12];

    assign rd_kind         = read_cmd_payload[1:0];
    assign rd_engine       = read_cmd_payload[3:2];
    assign rd_row          = read_cmd_payload[9:4];

    assign load_target_busy = eng_busy[load_engine_id];
    assign start_any_selected = (start_mask != 4'b0000);
    assign start_any_busy = |(start_mask & eng_busy);

    assign load_legal  = (load_opcode == 2'b00) &&
                         ((OPERAND_BANKS == 1) ? (load_bank_sel == 1'b0) : 1'b1);

    assign start_legal = (start_opcode == 8'h01) &&
                         ((OPERAND_BANKS == 1) ? (start_bank_raw == 2'b00) : (start_bank_raw < OPERAND_BANKS[1:0]));

    always_comb begin
        load_ctrl_ready = 1'b0;
        load_data_ready = 1'b0;
        if (load_legal && !load_target_busy) begin
            load_ctrl_ready = load_data_valid;
            load_data_ready = load_ctrl_valid;
        end

        start_cmd_ready = 1'b0;
        if (start_legal && start_any_selected && !start_any_busy) begin
            start_cmd_ready = 1'b1;
        end

        read_cmd_ready = ~read_rsp_valid_r;
    end

    assign load_fire  = load_ctrl_valid && load_data_valid && load_ctrl_ready && load_data_ready;
    assign start_fire = start_cmd_valid && start_cmd_ready;
    assign read_fire  = read_cmd_valid && read_cmd_ready;

    assign busy_vec = eng_busy;
    assign done_vec = eng_done;

    genvar e;
    generate
        for (e = 0; e < NUM_ENGINES; e++) begin : g_engine
            assign eng_load_en[e] = load_fire && (load_engine_id == e[1:0]);
            assign eng_start[e]   = start_fire && start_mask[e];
            assign eng_acc_rd_idx[e] = combine_active ? combine_row : rd_row[ROW_W-1:0];

            gemv_projection_engine #(
                .ROWS(ROWS),
                .LANES(LANES),
                .K(K),
                .OPERAND_BANKS(OPERAND_BANKS),
                .ACC_W(ACC_W)
            ) u_engine (
                .clk(clk),
                .rst(rst),
                .load_en(eng_load_en[e]),
                .load_operand_sel(load_operand_sel),
                .load_group_idx(load_group_idx[ROW_W-1:0]),
                .load_bank_sel(load_bank_sel),
                .load_addr_step(load_addr_step[$clog2(K/LANES)-1:0]),
                .load_data_256(load_data_payload[(16*LANES)-1:0]),
                .start(eng_start[e]),
                .start_bank_sel(start_bank_sel),
                .busy(eng_busy[e]),
                .done(eng_done[e]),
                .acc_row_rd_idx(eng_acc_rd_idx[e]),
                .acc_row_rd_data(eng_acc_rd_data[e]),
                .acc_valid(eng_acc_valid[e])
            );
        end
    endgenerate

    always_comb begin
        case (rd_engine)
            2'd0: proj_sel = eng_acc_rd_data[0];
            2'd1: proj_sel = eng_acc_rd_data[1];
            2'd2: proj_sel = eng_acc_rd_data[2];
            default: proj_sel = eng_acc_rd_data[3];
        endcase

        case (rd_kind)
            2'd0: rsp_value49 = $signed({{(OUT_W-ACC_W){proj_sel[ACC_W-1]}}, proj_sel});
            2'd1: rsp_value49 = combined_real[rd_row];
            2'd2: rsp_value49 = combined_imag[rd_row];
            default: rsp_value49 = '0;
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            error_flag         <= 1'b0;
            read_rsp_valid_r   <= 1'b0;
            read_rsp_payload_r <= '0;
            full_job_pending   <= 1'b0;
            combine_active     <= 1'b0;
            combine_row        <= '0;
            combined_valid     <= 1'b0;
            for (rr = 0; rr < ROWS; rr++) begin
                combined_real[rr] <= '0;
                combined_imag[rr] <= '0;
            end
        end else begin
            if ((load_ctrl_valid && load_data_valid && (!load_legal || load_target_busy)) ||
                (start_cmd_valid && (!start_legal || (start_any_selected && start_any_busy) || !start_any_selected))) begin
                error_flag <= 1'b1;
            end

            if (start_fire) begin
                error_flag <= 1'b0;
                if (start_mask == 4'b1111) begin
                    full_job_pending <= 1'b1;
                    combine_active   <= 1'b0;
                    combine_row      <= '0;
                    combined_valid   <= 1'b0;
                end
            end

            if (full_job_pending && !combine_active && (eng_done == 4'b1111)) begin
                combine_active <= 1'b1;
                combine_row    <= '0;
            end else if (combine_active) begin
                combined_real[combine_row] <=
                    $signed({{(OUT_W-ACC_W){eng_acc_rd_data[0][ACC_W-1]}}, eng_acc_rd_data[0]}) -
                    $signed({{(OUT_W-ACC_W){eng_acc_rd_data[1][ACC_W-1]}}, eng_acc_rd_data[1]});
                combined_imag[combine_row] <=
                    $signed({{(OUT_W-ACC_W){eng_acc_rd_data[2][ACC_W-1]}}, eng_acc_rd_data[2]}) +
                    $signed({{(OUT_W-ACC_W){eng_acc_rd_data[3][ACC_W-1]}}, eng_acc_rd_data[3]});

                if (combine_row == ROWS-1) begin
                    combine_active   <= 1'b0;
                    full_job_pending <= 1'b0;
                    combined_valid   <= 1'b1;
                end else begin
                    combine_row <= combine_row + 1'b1;
                end
            end

            if (read_rsp_valid_r && read_rsp_ready) begin
                read_rsp_valid_r <= 1'b0;
            end

            if (read_fire) begin
                read_rsp_valid_r         <= 1'b1;
                read_rsp_payload_r[48:0] <= rsp_value49;
                read_rsp_payload_r[50:49]<= rd_kind;
                read_rsp_payload_r[52:51]<= rd_engine;
                read_rsp_payload_r[58:53]<= rd_row;
                read_rsp_payload_r[63:59]<= 5'b0;
            end
        end
    end

    assign read_rsp_valid   = read_rsp_valid_r;
    assign read_rsp_payload = read_rsp_payload_r;

endmodule
