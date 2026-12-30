module b0001_01_qkv_top #(
    parameter int P_ENGINES       = 3,
    parameter int P_M             = 32,
    parameter int P_N             = 48,
    parameter int P_K             = 64,
    parameter int P_OPERAND_BANKS = 1,
    parameter int P_LOAD_DATA_W   = 512,
    parameter int P_RESULT_W      = 64
) (
    input  logic                     clk,
    input  logic                     rst,

    input  logic                     load_valid,
    output logic                     load_ready,
    input  logic [P_LOAD_DATA_W-1:0] load_data,
    input  logic [1:0]               load_engine_sel,
    input  logic [1:0]               load_operand_sel,
    input  logic                     load_bank_sel,
    input  logic                     load_group_idx,
    input  logic [10:0]              load_addr,

    input  logic                     start_valid,
    output logic                     start_ready,
    input  logic [7:0]               start_payload,

    input  logic                     read_req_valid,
    output logic                     read_req_ready,
    input  logic [12:0]              read_req_payload,

    output logic                     read_rsp_valid,
    input  logic                     read_rsp_ready,
    output logic [P_RESULT_W-1:0]    read_rsp_payload,
    output logic                     read_rsp_error,

    output logic [P_ENGINES-1:0]     eng_busy,
    output logic [P_ENGINES-1:0]     eng_done,
    output logic                     error_sticky
);

    localparam int unsigned C_READ_ROW_MAX = P_M;
    localparam int unsigned C_READ_COL_MAX = P_N;

    logic [P_ENGINES-1:0] eng_proto_error;
    logic [P_ENGINES-1:0] eng_read_req_valid;
    logic [P_ENGINES-1:0] eng_read_data_valid;
    logic signed [47:0]   eng_read_data [0:P_ENGINES-1];
    logic [P_ENGINES*48-1:0] eng_read_data_flat;

    logic [P_ENGINES-1:0] eng_load_we;
    logic                 eng_load_operand_is_a;

    logic [P_ENGINES-1:0] start_pulse;
    logic [P_ENGINES-1:0] start_bank_sel_vec;

    logic [1:0] req_engine;
    logic [4:0] req_row;
    logic [5:0] req_col;

    logic load_xfer, start_xfer, read_req_xfer;

    logic load_is_a, load_is_b;
    logic load_operand_legal, load_bank_legal, load_addr_legal;
    logic load_group_legal;
    logic load_engine_legal;
    logic load_busy_target;

    logic [2:0] start_mask;
    logic       start_sum_clear;
    logic [P_ENGINES-1:0] selected_idle;
    logic start_empty_idle;
    logic start_busy_overlap;

    logic read_illegal_local;
    logic read_legal_engine;
    logic read_legal_row;
    logic read_legal_col;
    logic read_busy_selected;

    assign load_ready  = 1'b1;
    assign start_ready = 1'b1;

    assign load_xfer = load_valid & load_ready;
    assign start_xfer = start_valid & start_ready;
    assign read_req_xfer = read_req_valid & read_req_ready;

    assign req_engine = read_req_payload[12:11];
    assign req_row    = read_req_payload[10:6];
    assign req_col    = read_req_payload[5:0];

    assign load_is_a = (load_operand_sel == 2'b00);
    assign load_is_b = (load_operand_sel == 2'b01);
    assign load_operand_legal = load_is_a | load_is_b;
    assign load_bank_legal = (P_OPERAND_BANKS == 1) ? (load_bank_sel == 1'b0) : 1'b1;
    assign load_addr_legal = ($unsigned(load_addr) < $unsigned(P_K));
    assign load_group_legal = load_is_a ? (load_group_idx == 1'b0) : 1'b1;

    assign load_engine_legal =
        (load_is_a && (($unsigned(load_engine_sel) < $unsigned(P_ENGINES)) || (load_engine_sel == 2'b11))) ||
        (load_is_b &&  ($unsigned(load_engine_sel) < $unsigned(P_ENGINES)));

    always_comb begin
        load_busy_target = 1'b0;
        if (load_is_a && (load_engine_sel == 2'b11)) begin
            for (int e = 0; e < P_ENGINES; e++) begin
                if (eng_busy[e]) load_busy_target = 1'b1;
            end
        end else if ($unsigned(load_engine_sel) < $unsigned(P_ENGINES)) begin
            for (int e = 0; e < P_ENGINES; e++) begin
                if (load_engine_sel == e[1:0]) load_busy_target = eng_busy[e];
            end
        end
    end

    always_comb begin
        eng_load_we = '0;
        eng_load_operand_is_a = load_is_a;
        if (load_xfer && load_operand_legal && load_bank_legal && load_addr_legal && load_group_legal && load_engine_legal) begin
            for (int e = 0; e < P_ENGINES; e++) begin
                if (load_is_a) begin
                    if ((load_engine_sel == 2'b11 || load_engine_sel == e[1:0]) && !eng_busy[e]) eng_load_we[e] = 1'b1;
                end else begin
                    if ((load_engine_sel == e[1:0]) && !eng_busy[e]) eng_load_we[e] = 1'b1;
                end
            end
        end
    end

    assign start_mask     = start_payload[2:0];
    assign start_sum_clear = start_payload[3];

    always_comb begin
        selected_idle = '0;
        for (int e = 0; e < P_ENGINES; e++) begin
            if (start_mask[e] && !eng_busy[e]) selected_idle[e] = 1'b1;
        end
    end

    assign start_empty_idle   = (selected_idle == '0);
    assign start_busy_overlap = ((start_mask[P_ENGINES-1:0] & eng_busy) != '0);

    always_comb begin
        start_pulse = '0;
        start_bank_sel_vec = '0;
        if (start_xfer) begin
            for (int e = 0; e < P_ENGINES; e++) begin
                if (selected_idle[e]) begin
                    start_pulse[e] = 1'b1;
                    start_bank_sel_vec[e] = start_payload[4+e];
                end
            end
        end
    end

    assign read_legal_engine = ($unsigned(req_engine) < $unsigned(P_ENGINES));
    assign read_legal_row    = ($unsigned(req_row)    < C_READ_ROW_MAX);
    assign read_legal_col    = ($unsigned(req_col)    < C_READ_COL_MAX);

    always_comb begin
        read_busy_selected = 1'b0;
        for (int e = 0; e < P_ENGINES; e++) begin
            if (req_engine == e[1:0]) read_busy_selected = eng_busy[e];
        end
    end

    assign read_illegal_local =
        (!read_legal_engine) ||
        (!read_legal_row) ||
        (!read_legal_col) ||
        (read_legal_engine && read_busy_selected);

    always_ff @(posedge clk) begin
        if (rst) begin
            error_sticky <= 1'b0;
        end else begin
            if (|eng_proto_error) error_sticky <= 1'b1;
            if (load_xfer && (!load_operand_legal || !load_bank_legal || !load_addr_legal || !load_group_legal || !load_engine_legal || load_busy_target)) error_sticky <= 1'b1;
            if (start_xfer && (start_mask == 3'b000 || start_empty_idle || start_busy_overlap)) error_sticky <= 1'b1;
            if (read_req_xfer && read_illegal_local) error_sticky <= 1'b1;
        end
    end

    for (genvar e = 0; e < P_ENGINES; e++) begin : g_eng
        qkv_gemm_engine #(
            .P_M(P_M),
            .P_N(P_N),
            .P_K(P_K),
            .P_OPERAND_BANKS(P_OPERAND_BANKS)
        ) u_engine (
            .clk              (clk),
            .rst              (rst),
            .load_we          (eng_load_we[e]),
            .load_operand_is_a(eng_load_operand_is_a),
            .load_bank_sel    (load_bank_sel),
            .load_group_idx   (load_group_idx),
            .load_addr        (load_addr),
            .load_data        (load_data[511:0]),
            .start_pulse      (start_pulse[e]),
            .start_bank_sel   (start_bank_sel_vec[e]),
            .sum_clear        (start_sum_clear),
            .busy             (eng_busy[e]),
            .done             (eng_done[e]),
            .read_req_valid   (eng_read_req_valid[e]),
            .read_row         (req_row),
            .read_col         (req_col),
            .read_data        (eng_read_data[e]),
            .read_data_valid  (eng_read_data_valid[e]),
            .proto_error      (eng_proto_error[e])
        );

        assign eng_read_data_flat[e*48 +: 48] = eng_read_data[e];
    end

    readout_arbiter #(
        .P_ENGINES(P_ENGINES),
        .P_M(P_M),
        .P_N(P_N),
        .P_RESULT_W(P_RESULT_W)
    ) u_readout (
        .clk               (clk),
        .rst               (rst),
        .req_valid         (read_req_valid),
        .req_ready         (read_req_ready),
        .req_engine        (req_engine),
        .req_row           (req_row),
        .req_col           (req_col),
        .eng_read_req_valid(eng_read_req_valid),
        .eng_read_data     (eng_read_data_flat),
        .eng_read_data_valid(eng_read_data_valid),
        .eng_busy          (eng_busy),
        .rsp_valid         (read_rsp_valid),
        .rsp_ready         (read_rsp_ready),
        .rsp_payload       (read_rsp_payload),
        .rsp_error         (read_rsp_error)
    );

endmodule
