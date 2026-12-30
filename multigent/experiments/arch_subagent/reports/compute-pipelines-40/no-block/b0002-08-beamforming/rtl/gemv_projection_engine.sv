module gemv_projection_engine #(
    parameter int ROWS          = 64,
    parameter int LANES         = 16,
    parameter int K             = 1024,
    parameter int OPERAND_BANKS = 1,
    parameter int ACC_W         = 48
) (
    input  logic                             clk,
    input  logic                             rst,
    input  logic                             load_en,
    input  logic                             load_operand_sel,
    input  logic [$clog2(ROWS)-1:0]          load_group_idx,
    input  logic [0:0]                       load_bank_sel,
    input  logic [$clog2(K/LANES)-1:0]       load_addr_step,
    input  logic [16*LANES-1:0]              load_data_256,
    input  logic                             start,
    input  logic [0:0]                       start_bank_sel,
    output logic                             busy,
    output logic                             done,
    input  logic [$clog2(ROWS)-1:0]          acc_row_rd_idx,
    output logic signed [ACC_W-1:0]          acc_row_rd_data,
    output logic                             acc_valid
);

    localparam int K_STEPS    = (K / LANES);
    localparam int BANK_W     = (OPERAND_BANKS <= 1) ? 1 : $clog2(OPERAND_BANKS);
    localparam int DOT_W      = 32 + $clog2(LANES);
    localparam int STEP_CNT_W = $clog2(K_STEPS + 1);

    logic signed [ACC_W-1:0] acc_regs [0:ROWS-1];

    logic [16*LANES-1:0] vector_rd_q [0:OPERAND_BANKS-1];
    logic [16*LANES-1:0] weight_rd_q [0:OPERAND_BANKS-1][0:ROWS-1];

    logic [16*LANES-1:0] vector_sel;
    logic [16*LANES-1:0] weight_sel [0:ROWS-1];

    logic [STEP_CNT_W-1:0] issue_count;
    logic [STEP_CNT_W-1:0] acc_count;

    logic [BANK_W-1:0] active_bank;
    logic read_issue_en;
    logic read_data_valid;

    logic signed [DOT_W-1:0] row_dot_sum [0:ROWS-1];
    logic row_dot_valid [0:ROWS-1];

    integer r;

    assign read_issue_en = busy && (issue_count < K_STEPS);

    genvar b, gr;
    generate
        for (b = 0; b < OPERAND_BANKS; b++) begin : g_bank
            (* ram_style = "block" *) logic [16*LANES-1:0] vector_mem [0:K_STEPS-1];

            always_ff @(posedge clk) begin
                if (load_en && load_operand_sel && (load_bank_sel == b[BANK_W-1:0])) begin
                    vector_mem[load_addr_step] <= load_data_256;
                end
                if (read_issue_en) begin
                    vector_rd_q[b] <= vector_mem[issue_count[$clog2(K/LANES)-1:0]];
                end
            end

            for (gr = 0; gr < ROWS; gr++) begin : g_row
                (* ram_style = "block" *) logic [16*LANES-1:0] weight_mem [0:K_STEPS-1];

                always_ff @(posedge clk) begin
                    if (load_en && !load_operand_sel && (load_bank_sel == b[BANK_W-1:0]) &&
                        (load_group_idx == gr[$clog2(ROWS)-1:0])) begin
                        weight_mem[load_addr_step] <= load_data_256;
                    end
                    if (read_issue_en) begin
                        weight_rd_q[b][gr] <= weight_mem[issue_count[$clog2(K/LANES)-1:0]];
                    end
                end
            end
        end
    endgenerate

    assign vector_sel = vector_rd_q[active_bank];

    generate
        for (gr = 0; gr < ROWS; gr++) begin : g_row_dot
            assign weight_sel[gr] = weight_rd_q[active_bank][gr];

            lane16_dot_reduce #(
                .LANES(LANES)
            ) u_dot (
                .clk(clk),
                .en(read_data_valid),
                .a_vec(weight_sel[gr]),
                .b_vec(vector_sel),
                .sum_out(row_dot_sum[gr]),
                .sum_valid(row_dot_valid[gr])
            );
        end
    endgenerate

    assign acc_row_rd_data = acc_regs[acc_row_rd_idx];

    always_ff @(posedge clk) begin
        if (rst) begin
            busy            <= 1'b0;
            done            <= 1'b0;
            acc_valid       <= 1'b0;
            issue_count     <= '0;
            acc_count       <= '0;
            active_bank     <= '0;
            read_data_valid <= 1'b0;
        end else begin
            if (start && !busy) begin
                busy            <= 1'b1;
                done            <= 1'b0;
                acc_valid       <= 1'b0;
                issue_count     <= '0;
                acc_count       <= '0;
                active_bank     <= start_bank_sel;
                read_data_valid <= 1'b0;
                for (r = 0; r < ROWS; r++) begin
                    acc_regs[r] <= '0;
                end
            end else begin
                read_data_valid <= read_issue_en;

                if (read_issue_en) begin
                    issue_count <= issue_count + 1'b1;
                end

                if (row_dot_valid[0] && busy) begin
                    for (r = 0; r < ROWS; r++) begin
                        acc_regs[r] <= acc_regs[r] +
                            $signed({{(ACC_W-DOT_W){row_dot_sum[r][DOT_W-1]}}, row_dot_sum[r]});
                    end

                    if (acc_count == (K_STEPS - 1)) begin
                        busy      <= 1'b0;
                        done      <= 1'b1;
                        acc_valid <= 1'b1;
                    end
                    acc_count <= acc_count + 1'b1;
                end
            end
        end
    end

endmodule
