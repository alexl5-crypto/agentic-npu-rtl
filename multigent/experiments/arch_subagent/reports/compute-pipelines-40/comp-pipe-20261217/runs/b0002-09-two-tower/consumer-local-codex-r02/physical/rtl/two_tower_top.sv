module two_tower_top #(
    parameter int NUM_ENGINES       = 2,
    parameter int ROWS_PER_ENGINE   = 128,
    parameter int LANES_PER_WORD    = 16,
    parameter int K_TOTAL           = 1024,
    parameter int K_WORDS           = 64,
    parameter int LOAD_DATA_W       = 512,
    parameter int GEMV_DATA_W       = 256,
    parameter int ACC_W             = 48,
    parameter int RESULT_W          = 64,
    parameter int REDUCE_PIPE_STAGES= 5
) (
    input  logic                               clk,
    input  logic                               rst,

    input  logic                               load_valid,
    output logic                               load_ready,
    input  logic [LOAD_DATA_W-1:0]             load_payload,
    input  logic [$clog2(NUM_ENGINES)-1:0]     load_engine_id,
    input  logic                               load_operand_sel,
    input  logic [$clog2(ROWS_PER_ENGINE)-1:0] load_group_index,
    input  logic [$clog2(K_WORDS)-1:0]         load_addr_word,

    input  logic                               start_valid,
    output logic                               start_ready,
    input  logic [(2*NUM_ENGINES):0]           start_payload,
    input  logic [NUM_ENGINES-1:0]             start_mask,
    input  logic [NUM_ENGINES-1:0]             start_sum_clear,
    input  logic                               start_bank_select,

    input  logic                               read_req_valid,
    output logic                               read_req_ready,
    input  logic [$clog2(NUM_ENGINES)+$clog2(ROWS_PER_ENGINE)-1:0] read_req_payload,
    input  logic [$clog2(NUM_ENGINES)-1:0]     read_engine_id,
    input  logic [$clog2(ROWS_PER_ENGINE)-1:0] read_row_index,

    output logic                               read_rsp_valid,
    input  logic                               read_rsp_ready,
    output logic [RESULT_W-1:0]                read_rsp_payload,
    output logic [$clog2(NUM_ENGINES)-1:0]     rsp_engine_id,
    output logic [$clog2(ROWS_PER_ENGINE)-1:0] rsp_row_index,
    output logic                               rsp_error,

    output logic [NUM_ENGINES-1:0]             busy_mask,
    output logic [NUM_ENGINES-1:0]             done_mask,
    output logic                               error_sticky
);

    localparam int EID_W = $clog2(NUM_ENGINES);
    localparam int RID_W = $clog2(ROWS_PER_ENGINE);

    logic [NUM_ENGINES-1:0] eng_start;
    logic [NUM_ENGINES-1:0] eng_busy;
    logic [NUM_ENGINES-1:0] eng_done;
    logic [NUM_ENGINES-1:0] eng_protocol_error;

    logic [NUM_ENGINES-1:0] eng_load_valid;
    logic [NUM_ENGINES-1:0] eng_load_ready;

    logic [NUM_ENGINES-1:0] eng_read_req_valid;
    logic [NUM_ENGINES-1:0] eng_read_req_ready;

    logic [NUM_ENGINES-1:0] eng_read_rsp_valid;
    logic [NUM_ENGINES-1:0] eng_read_rsp_ready;
    logic [RESULT_W-1:0]    eng_read_rsp_data [0:NUM_ENGINES-1];
    logic [RID_W-1:0]       eng_read_rsp_row  [0:NUM_ENGINES-1];
    logic [NUM_ENGINES-1:0] eng_read_rsp_error;

    logic local_error_sticky;

    logic start_fire;
    logic start_payload_ok;
    logic start_legal;
    logic start_any_busy;

    logic read_fire;
    logic read_payload_ok;

    logic pending_read;
    logic [EID_W-1:0] pending_engine;

    assign busy_mask = eng_busy;
    assign done_mask = eng_done;

    genvar gi;
    generate
        for (gi = 0; gi < NUM_ENGINES; gi++) begin : g_eng
            assign eng_load_valid[gi] = load_valid && (load_engine_id == gi[EID_W-1:0]);
            assign eng_read_req_valid[gi] = read_fire && read_payload_ok && (read_engine_id == gi[EID_W-1:0]);
            assign eng_start[gi] = start_fire && start_legal && start_mask[gi];

            assign eng_read_rsp_ready[gi] = (pending_read && (pending_engine == gi[EID_W-1:0])) ? read_rsp_ready : 1'b0;

            gemv_engine #(
                .ROWS_PER_ENGINE(ROWS_PER_ENGINE),
                .LANES_PER_WORD(LANES_PER_WORD),
                .K_WORDS(K_WORDS),
                .GEMV_DATA_W(GEMV_DATA_W),
                .ACC_W(ACC_W),
                .RESULT_W(RESULT_W),
                .REDUCE_PIPE_STAGES(REDUCE_PIPE_STAGES)
            ) u_engine (
                .clk(clk),
                .rst(rst),
                .start(eng_start[gi]),
                .sum_clear(start_sum_clear[gi]),
                .bank_select(start_bank_select),
                .busy(eng_busy[gi]),
                .done(eng_done[gi]),
                .load_valid(eng_load_valid[gi]),
                .load_ready(eng_load_ready[gi]),
                .load_operand_sel(load_operand_sel),
                .load_group_index(load_group_index),
                .load_addr_word(load_addr_word),
                .load_data_low(load_payload[GEMV_DATA_W-1:0]),
                .read_req_valid(eng_read_req_valid[gi]),
                .read_req_ready(eng_read_req_ready[gi]),
                .read_req_row(read_row_index),
                .read_rsp_valid(eng_read_rsp_valid[gi]),
                .read_rsp_ready(eng_read_rsp_ready[gi]),
                .read_rsp_data(eng_read_rsp_data[gi]),
                .read_rsp_row(eng_read_rsp_row[gi]),
                .read_rsp_error(eng_read_rsp_error[gi]),
                .protocol_error(eng_protocol_error[gi])
            );
        end
    endgenerate

    assign load_ready = eng_load_ready[load_engine_id];

    assign start_ready = 1'b1;
    assign start_fire = start_valid && start_ready;
    assign start_any_busy = |(start_mask & eng_busy);
    assign start_payload_ok = (start_payload == {start_bank_select, start_sum_clear, start_mask});
    assign start_legal = (start_bank_select == 1'b0) && (start_mask != '0) && !start_any_busy && start_payload_ok;

    assign read_payload_ok = (read_req_payload == {read_engine_id, read_row_index});
    assign read_req_ready = (!pending_read) && eng_read_req_ready[read_engine_id];
    assign read_fire = read_req_valid && read_req_ready;

    always_ff @(posedge clk) begin
        if (rst) begin
            pending_read      <= 1'b0;
            pending_engine    <= '0;
            local_error_sticky<= 1'b0;
        end else begin
            if (|eng_protocol_error) begin
                local_error_sticky <= 1'b1;
            end

            if (start_fire && !start_legal) begin
                local_error_sticky <= 1'b1;
            end

            if (read_fire && !read_payload_ok) begin
                local_error_sticky <= 1'b1;
            end

            if (read_fire && read_payload_ok) begin
                pending_read   <= 1'b1;
                pending_engine <= read_engine_id;
            end

            if (pending_read && eng_read_rsp_valid[pending_engine] && read_rsp_ready) begin
                pending_read <= 1'b0;
            end
        end
    end

    always_comb begin
        read_rsp_valid   = 1'b0;
        read_rsp_payload = '0;
        rsp_engine_id    = '0;
        rsp_row_index    = '0;
        rsp_error        = 1'b0;

        if (pending_read) begin
            read_rsp_valid   = eng_read_rsp_valid[pending_engine];
            read_rsp_payload = eng_read_rsp_data[pending_engine];
            rsp_engine_id    = pending_engine;
            rsp_row_index    = eng_read_rsp_row[pending_engine];
            rsp_error        = eng_read_rsp_error[pending_engine];
        end
    end

    assign error_sticky = local_error_sticky;

endmodule
