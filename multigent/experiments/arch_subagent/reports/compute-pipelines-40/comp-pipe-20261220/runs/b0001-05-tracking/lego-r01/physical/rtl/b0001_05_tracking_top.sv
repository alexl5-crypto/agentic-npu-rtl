module b0001_05_tracking_top #(
    parameter int ENGINES                    = 2,
    parameter int GEMM_ROWS                  = 48,
    parameter int GEMM_COLS                  = 48,
    parameter int K_DEPTH                    = 64,
    parameter int GEMM_OPERAND_BANKS         = 1,
    parameter int LOAD_LANES_PER_BEAT        = 32,
    parameter int BANK_SEL_W                 = 1,
    parameter int MAX_OUTSTANDING_RESULT_REQ = 1,
    parameter int RESULT_RSP_LATENCY         = 2
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               cmd_valid,
    output logic               cmd_ready,
    input  logic [4:0]         cmd_payload,
    input  logic               load_valid,
    output logic               load_ready,
    input  logic [511:0]       load_payload,
    input  logic               load_engine_id,
    input  logic               load_operand_sel,
    input  logic               load_bank_sel,
    input  logic               load_group_idx,
    input  logic [5:0]         load_k_addr,
    input  logic               result_req_valid,
    output logic               result_req_ready,
    input  logic [12:0]        result_req_payload,
    output logic               result_rsp_valid,
    input  logic               result_rsp_ready,
    output logic signed [63:0] result_rsp_payload,
    output logic [1:0]         busy,
    output logic [1:0]         done,
    output logic [1:0]         error
);

    // One bank, explicit per-engine start mask, mandatory fresh sums.
    wire [1:0] selected = cmd_payload[1:0];
    wire [1:0] invalid_bank = cmd_payload[4:3];
    wire start = !rst && cmd_valid && cmd_ready;
    wire [1:0] launch = selected & ~invalid_bank & {2{start && cmd_payload[2]}};
    wire [1:0] wr = (load_engine_id ? 2'b10 : 2'b01)
        & {2{!rst && load_valid && load_ready && !load_bank_sel}};
    wire read_engine = result_req_payload[0];
    wire [5:0] row = result_req_payload[6:1];
    wire [5:0] col = result_req_payload[12:7];
    wire occupied,unused_error;
    assign cmd_ready = !(|(selected & busy));
    assign load_ready = !busy[load_engine_id];
    assign result_req_ready = !occupied && done[read_engine] && row<48 && col<48;
    for (genvar g=0; g<2; g++) begin : sticky
        always_ff @(posedge clk) begin
            if (rst) error[g] <= 0;
            else if ((load_valid && load_engine_id==g[0] && (busy[g] || load_bank_sel))
                 || (start && selected[g] && (!cmd_payload[2] || invalid_bank[g]))
                 || (result_req_valid && !occupied && read_engine==g[0] && !result_req_ready))
                error[g] <= 1;
        end
    end
    cp_p4_tracking_pair #(
        .K(K_DEPTH),.RUN_EDGES(K_DEPTH+GEMM_ROWS+GEMM_COLS+1),
        .RESPONSE_EDGES(9),.PREPARE(1'b1)
    ) pair (
        .clk,.rst,.launch,.wr,.fresh(1'b1),.operand_b(load_operand_sel),
        .group_hi(load_group_idx),.addr(load_k_addr),.load_data(load_payload),
        .busy,.done,.read_fire(!rst && result_req_valid && result_req_ready),
        .read_bad(1'b0),.read_engine,.read_row(row),.read_col(col),.occupied,
        .reply_valid(result_rsp_valid),.reply_ready(result_rsp_ready),
        .reply_data(result_rsp_payload),.reply_error(unused_error));
endmodule
