module b0001_07_lstm_top #(
    parameter int ENGINE_COUNT    = 4,
    parameter int ROWS            = 64,
    parameter int LANES           = 16,
    parameter int K_DEPTH         = 512,
    parameter int K_WORDS         = 32,
    parameter int ACC_WIDTH       = 48,
    parameter int LOAD_DATA_WIDTH = 512,
    parameter int PIPE_STAGES_MAC = 6
) (
    input  logic                                             clk,
    input  logic                                             rst,
    input  logic                                             start_valid,
    output logic                                             start_ready,
    input  logic [ENGINE_COUNT-1:0]                          start_mask,
    input  logic [ENGINE_COUNT-1:0]                          sum_clear_mask,
    input  logic                                             load_valid,
    output logic                                             load_ready,
    input  logic [((ENGINE_COUNT>1)?$clog2(ENGINE_COUNT):1)-1:0] load_engine_id,
    input  logic                                             load_operand_sel,
    input  logic [((ROWS>1)?$clog2(ROWS):1)-1:0]             load_group_index,
    input  logic [((K_WORDS>1)?$clog2(K_WORDS):1)-1:0]       load_addr_word,
    input  logic [LOAD_DATA_WIDTH-1:0]                       load_data,
    input  logic                                             req_valid,
    output logic                                             req_ready,
    input  logic [((ENGINE_COUNT>1)?$clog2(ENGINE_COUNT):1)-1:0] req_engine_id,
    input  logic [((ROWS>1)?$clog2(ROWS):1)-1:0]             req_row_index,
    output logic                                             rsp_valid,
    input  logic                                             rsp_ready,
    output logic [((ENGINE_COUNT>1)?$clog2(ENGINE_COUNT):1)-1:0] rsp_engine_id,
    output logic [((ROWS>1)?$clog2(ROWS):1)-1:0]             rsp_row_index,
    output logic [1:0]                                       rsp_status,
    output logic signed [63:0]                               rsp_data,
    output logic [ENGINE_COUNT-1:0]                          engine_busy,
    output logic [ENGINE_COUNT-1:0]                          engine_done,
    output logic                                             error_pulse
);

    localparam int EW = $clog2(ENGINE_COUNT);
    logic signed [47:0] read_value [0:ENGINE_COUNT-1];
    wire reject_start = |(start_mask & (engine_busy | ~sum_clear_mask));
    wire reject_load = load_operand_sel ? engine_busy[load_engine_id] :
                                          (|engine_busy || load_group_index != 0);
    assign start_ready = !rst;
    assign load_ready = !rst;
    assign req_ready = !rst && !rsp_valid;
    wire start_ok = start_valid && start_ready && !reject_start;
    wire read_fire = req_valid && req_ready;
    wire broadcast_load = load_valid && load_ready && !load_operand_sel && !reject_load;

    // A rejected command only raises the diagnostic. For weight traffic
    // busy is applied by the addressed engine, not a shared busy selector.
    always_ff @(posedge clk) begin
        if (rst) begin
            error_pulse <= 1'b0;
            rsp_valid <= 1'b0;
            rsp_engine_id <= '0;
            rsp_row_index <= '0;
            rsp_status <= '0;
        end else begin
            error_pulse <= (start_valid && reject_start) || (load_valid && reject_load);
            if (read_fire) begin
                rsp_valid <= 1'b1;
                rsp_engine_id <= req_engine_id;
                rsp_row_index <= req_row_index;
                rsp_status <= engine_done[req_engine_id] ? 2'b00 : 2'b01;
            end else if (rsp_valid && rsp_ready)
                rsp_valid <= 1'b0;
        end
    end
    assign rsp_data = (rsp_valid && rsp_status == 2'b00)
                    ? 64'($signed(read_value[rsp_engine_id])) : 64'sd0;

    for (genvar e=0; e<ENGINE_COUNT; e++) begin : g_engines
        cp_p2_lstm_engine #(.ROWS(ROWS),.BLOCKS(K_WORDS),.GROUP_ROWS(8)) u_engine (
            .clk, .rst, .launch(start_ok && start_mask[e]),
            .weight_cmd(load_valid && load_ready && load_operand_sel && load_engine_id == EW'(e)),
            .vector_cmd(broadcast_load), .load_row(load_group_index),
            .load_word(load_addr_word), .load_payload(load_data[255:0]),
            .busy(engine_busy[e]), .done(engine_done[e]),
            .snapshot(read_fire && req_engine_id == EW'(e)),
            .read_row(req_row_index), .read_value(read_value[e])
        );
    end
    if (LANES != 16 || K_WORDS*LANES != K_DEPTH || ACC_WIDTH != 48 ||
        LOAD_DATA_WIDTH != 512 || PIPE_STAGES_MAC != 6)
        initial $fatal(1,"Unexpected fixed-size LSTM service parameters");
endmodule
