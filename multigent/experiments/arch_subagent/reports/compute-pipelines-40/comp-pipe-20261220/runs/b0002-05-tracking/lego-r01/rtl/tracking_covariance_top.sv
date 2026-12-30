module tracking_covariance_top #(
    parameter int NUM_ENGINES         = 2,
    parameter int PE_ROWS             = 48,
    parameter int PE_COLS             = 48,
    parameter int PE_K                = 96,
    parameter int MAX_K_SUPPORTED     = 2048,
    parameter int OPERAND_BUFFERS     = 1,
    parameter int LANES_PER_LOAD_BEAT = 32,
    parameter int LOAD_DATA_W         = 512,
    parameter int RESULT_DATA_W       = 64,
    parameter int ACC_W               = 48,
    parameter int MAC_PIPE_STAGES     = 2
) (
    input  logic clk,
    input  logic rst,

    input  logic load_valid,
    output logic load_ready,
    input  logic [LOAD_DATA_W-1:0] load_data,
    input  logic [((NUM_ENGINES>1)?$clog2(NUM_ENGINES):1)-1:0] load_engine_id,
    input  logic [1:0] load_operand_sel,
    input  logic load_group_idx,
    input  logic load_bank_sel,
    input  logic [((MAX_K_SUPPORTED>1)?$clog2(MAX_K_SUPPORTED):1)-1:0] load_addr,

    input  logic start_valid,
    output logic start_ready,
    input  logic [NUM_ENGINES-1:0] start_mask,
    input  logic [NUM_ENGINES-1:0] start_bank_a_sel,
    input  logic [NUM_ENGINES-1:0] start_bank_b_sel,
    input  logic start_clear_accum,

    input  logic result_req_valid,
    output logic result_req_ready,
    input  logic [15:0] result_req_index,

    output logic result_rsp_valid,
    input  logic result_rsp_ready,
    output logic [RESULT_DATA_W-1:0] result_rsp_data,
    output logic result_rsp_error,

    output logic [NUM_ENGINES-1:0] busy_mask,
    output logic [NUM_ENGINES-1:0] done_mask,
    output logic error_sticky
);

    wire start = !rst && start_valid && start_ready;
    wire [1:0] launch = start_mask & {2{start}};
    wire address_ok = load_addr < PE_K;
    wire legal_load = address_ok && !load_operand_sel[1] && !load_bank_sel;
    wire [1:0] wr = (load_engine_id ? 2'b10 : 2'b01)
        & {2{!rst && load_valid && load_ready && legal_load}};
    wire occupied;
    wire read_engine = result_req_index[15];
    wire [5:0] row = result_req_index[14:9];
    wire [5:0] col = result_req_index[8:3];
    wire invalid_read = |result_req_index[2:0] || row>=48 || col>=48 || !done_mask[read_engine];
    assign start_ready = !(|(start_mask & busy_mask));
    assign load_ready = !busy_mask[load_engine_id];
    assign result_req_ready = !rst && !occupied;
    always_ff @(posedge clk) begin
        if (rst) error_sticky <= 0;
        else if ((load_valid && (!load_ready || !legal_load))
                || (start_valid && !start_ready)
                || (start && (|((start_bank_a_sel | start_bank_b_sel) & start_mask)))
                || (result_rsp_valid && result_rsp_error))
            error_sticky <= 1;
    end
    cp_p4_tracking_pair #(
        .K(PE_K),.RUN_EDGES(PE_K+PE_ROWS+PE_COLS+MAC_PIPE_STAGES+2),
        .RESPONSE_EDGES(12),.PREPARE(1'b0)
    ) pair (
        .clk,.rst,.launch,.wr,.fresh(start_clear_accum),.operand_b(load_operand_sel[0]),
        .group_hi(load_group_idx),.addr(load_addr[$clog2(PE_K)-1:0]),.load_data,
        .busy(busy_mask),.done(done_mask),.read_fire(result_req_valid && result_req_ready),
        .read_bad(invalid_read),.read_engine,.read_row(row),.read_col(col),.occupied,
        .reply_valid(result_rsp_valid),.reply_ready(result_rsp_ready),
        .reply_data(result_rsp_data),.reply_error(result_rsp_error));
endmodule
