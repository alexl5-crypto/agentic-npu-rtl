module result_selector_candidate #(
    parameter int GEMM_ROWS = 32,
    parameter int GEMM_COLS = 64,
    parameter int ACC_W     = 48
) (
    input  logic                                       clk,
    input  logic                                       rst,
    input  logic                                       req_valid,
    input  logic [$clog2(GEMM_ROWS)-1:0]              req_row,
    input  logic [$clog2(GEMM_COLS)-1:0]              req_col,
    input  logic signed [GEMM_ROWS*GEMM_COLS*ACC_W-1:0] acc_matrix_flat,
    output logic                                       rsp_valid,
    output logic signed [ACC_W-1:0]                   rsp_data
);

    localparam int ROW_W = $clog2(GEMM_ROWS);
    localparam int COL_W = $clog2(GEMM_COLS);
    localparam int ROW_SLICE_W = GEMM_COLS * ACC_W;

    logic v0, v1, v2;

    logic [ROW_W-1:0] row_s0;
    logic [COL_W-1:0] col_s0;
    logic [COL_W-1:0] col_s1;

    logic signed [ROW_SLICE_W-1:0] row_slice_comb;
    logic signed [ROW_SLICE_W-1:0] row_slice_s1;
    logic signed [ACC_W-1:0]       col_sel_comb;
    logic signed [ACC_W-1:0]       rsp_data_q;

    always_comb begin
        row_slice_comb = '0;
        for (int rr = 0; rr < GEMM_ROWS; rr++) begin
            if (row_s0 == ROW_W'(rr)) begin
                row_slice_comb = acc_matrix_flat[(rr*ROW_SLICE_W) +: ROW_SLICE_W];
            end
        end

        col_sel_comb = '0;
        for (int cc = 0; cc < GEMM_COLS; cc++) begin
            if (col_s1 == COL_W'(cc)) begin
                col_sel_comb = row_slice_s1[(cc*ACC_W) +: ACC_W];
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            v0         <= 1'b0;
            v1         <= 1'b0;
            v2         <= 1'b0;
            row_s0     <= '0;
            col_s0     <= '0;
            col_s1     <= '0;
            row_slice_s1 <= '0;
            rsp_data_q <= '0;
        end else begin
            v0 <= req_valid;
            if (req_valid) begin
                row_s0 <= req_row;
                col_s0 <= req_col;
            end

            v1 <= v0;
            if (v0) begin
                row_slice_s1 <= row_slice_comb;
                col_s1 <= col_s0;
            end

            v2 <= v1;
            if (v1) begin
                rsp_data_q <= col_sel_comb;
            end
        end
    end

    assign rsp_valid = v2;
    assign rsp_data  = rsp_data_q;

endmodule
