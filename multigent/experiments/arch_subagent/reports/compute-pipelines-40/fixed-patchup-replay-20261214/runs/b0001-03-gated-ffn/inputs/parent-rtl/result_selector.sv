module result_selector #(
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

    localparam int ROW_W          = $clog2(GEMM_ROWS);
    localparam int COL_W          = $clog2(GEMM_COLS);
    localparam int COL_GROUP_SIZE = 16;
    localparam int COL_GROUPS     = (GEMM_COLS + COL_GROUP_SIZE - 1) / COL_GROUP_SIZE;
    localparam int COL_LO_W       = $clog2(COL_GROUP_SIZE);
    localparam int COL_HI_W       = (COL_GROUPS <= 1) ? 1 : $clog2(COL_GROUPS);

    logic v0, v1, v2, v3;

    logic [ROW_W-1:0]    row_s0;
    logic [COL_LO_W-1:0] col_lo_s0;
    logic [COL_HI_W-1:0] col_hi_s0;

    logic [COL_HI_W-1:0] col_hi_s1;

    logic signed [ACC_W-1:0] group_data_comb [0:COL_GROUPS-1];
    logic signed [ACC_W-1:0] group_data_s1   [0:COL_GROUPS-1];

    logic signed [ACC_W-1:0] sel_group_comb;
    logic signed [ACC_W-1:0] sel_group_s2;
    logic signed [ACC_W-1:0] rsp_data_q;

    integer g, rr, lc;
    integer cc;

    always_comb begin
        for (g = 0; g < COL_GROUPS; g++) begin
            group_data_comb[g] = '0;
            for (rr = 0; rr < GEMM_ROWS; rr++) begin
                if (row_s0 == ROW_W'(rr)) begin
                    for (lc = 0; lc < COL_GROUP_SIZE; lc++) begin
                        cc = (g * COL_GROUP_SIZE) + lc;
                        if ((cc < GEMM_COLS) && (col_lo_s0 == COL_LO_W'(lc))) begin
                            group_data_comb[g] = acc_matrix_flat[((rr*GEMM_COLS + cc)*ACC_W) +: ACC_W];
                        end
                    end
                end
            end
        end

        sel_group_comb = '0;
        for (g = 0; g < COL_GROUPS; g++) begin
            if (col_hi_s1 == COL_HI_W'(g)) begin
                sel_group_comb = group_data_s1[g];
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            v0       <= 1'b0;
            v1       <= 1'b0;
            v2       <= 1'b0;
            v3       <= 1'b0;
            row_s0   <= '0;
            col_lo_s0<= '0;
            col_hi_s0<= '0;
            col_hi_s1<= '0;
            sel_group_s2 <= '0;
            rsp_data_q   <= '0;
            for (int gi = 0; gi < COL_GROUPS; gi++) begin
                group_data_s1[gi] <= '0;
            end
        end else begin
            v0 <= req_valid;
            if (req_valid) begin
                row_s0    <= req_row;
                col_lo_s0 <= COL_LO_W'(req_col % COL_GROUP_SIZE);
                col_hi_s0 <= COL_HI_W'(req_col / COL_GROUP_SIZE);
            end

            v1 <= v0;
            if (v0) begin
                col_hi_s1 <= col_hi_s0;
                for (int gi = 0; gi < COL_GROUPS; gi++) begin
                    group_data_s1[gi] <= group_data_comb[gi];
                end
            end

            v2 <= v1;
            if (v1) begin
                sel_group_s2 <= sel_group_comb;
            end

            v3 <= v2;
            if (v2) begin
                rsp_data_q <= sel_group_s2;
            end
        end
    end

    assign rsp_valid = v3;
    assign rsp_data  = rsp_data_q;

endmodule
