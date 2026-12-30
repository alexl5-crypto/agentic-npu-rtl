// Adapt a one-entry dispatch, retained done and spatial reply into the
// archived hybrid engine's done pulse and 10-edge internal response.
module cp_p4_hybrid_gemm #(
    parameter int GEMM_ROWS=32, GEMM_COLS=48, GEMM_K=96, GEMM_BANKS=1,
    parameter int K_MAX_SUPPORTED=2048
) (
    input logic clk,rst,load_valid,load_operand_sel,load_bank_sel,
    input logic [6:0] load_group_idx,
    input logic [$clog2(K_MAX_SUPPORTED)-1:0] load_addr_k,
    input logic [511:0] load_data_word,
    input logic start_pulse,start_bank_sel,clear_accum,read_req_valid,
    input logic [$clog2(GEMM_ROWS)-1:0] read_row_idx,
    input logic [$clog2(GEMM_COLS)-1:0] read_col_idx,
    output logic signed [47:0] read_data_s48,
    output logic read_data_valid,busy,done_pulse,error_sticky
);
    logic launch, fresh, wr, op, grp, was_busy;
    logic [$clog2(GEMM_K)-1:0] addr;
    logic [511:0] data;
    wire core_busy, core_done, valid;
    wire [63:0] reply;
    // Commit even the last accepted operand before reading k=0. Both a
    // pending launch and an active grid own the engine exclusively.
    assign busy = launch || core_busy;
    assign done_pulse = was_busy && core_done && !busy;
    always_ff @(posedge clk) begin
        if (rst) begin
            launch <= 0;
            wr <= 0;
            was_busy <= 0;
            error_sticky <= 0;
        end else begin
            launch <= start_pulse && !busy;
            was_busy <= busy;
            wr <= load_valid && !busy && !load_bank_sel &&
                  load_addr_k < $clog2(K_MAX_SUPPORTED)'(GEMM_K) &&
                  load_group_idx <= 7'(load_operand_sel);
            if ((load_valid || start_pulse) && busy) error_sticky <= 1;
        end
        fresh <= clear_accum;
        if (load_valid) begin
            data <= load_data_word;
            addr <= $clog2(GEMM_K)'(load_addr_k);
            op <= load_operand_sel;
            grp <= load_group_idx[0];
        end
    end

    cp_wave_stereo_engine #(
        .ROWS(GEMM_ROWS),.COLS(GEMM_COLS),.K(GEMM_K),
        .RUN_EDGES(GEMM_K+GEMM_ROWS+GEMM_COLS+7),.PAD_COLUMNS(1)
    ) tile (
        .clk,.rst,.wr,.operand_b(op),.group_hi(grp),.addr,.load_data(data),
        .launch,.fresh,.busy(core_busy),.done(core_done),
        .read_fire(read_req_valid),.read_index({6'(read_row_idx),6'(read_col_idx)}),
        .response_valid(valid),.response_ready(1'b1),.response(reply));

    // The top has reserved the scalar slot until it retires. Use the
    // remaining response cycles to return the selected word to the caller.
    logic [2:0] token;
    logic [47:0] ret0,ret1;
    always_ff @(posedge clk) begin
        token <= rst ? '0 : {token[1:0],valid};
        ret0 <= reply[47:0];
        ret1 <= ret0;
        read_data_s48 <= ret1;
    end
    assign read_data_valid = token[2];

    if (GEMM_ROWS!=32 || GEMM_COLS!=48 || GEMM_K!=96 || GEMM_BANKS!=1)
        initial $fatal(1, "Unsupported hybrid matrix geometry");
endmodule
