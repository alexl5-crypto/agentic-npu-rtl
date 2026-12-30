module gemv_engine #(
    parameter int ROWS_PER_ENGINE    = 128,
    parameter int LANES_PER_WORD     = 16,
    parameter int K_WORDS            = 64,
    parameter int GEMV_DATA_W        = 256,
    parameter int ACC_W              = 48,
    parameter int RESULT_W           = 64,
    parameter int REDUCE_PIPE_STAGES = 5
) (
    input  logic                               clk,
    input  logic                               rst,
    input  logic                               start,
    input  logic                               sum_clear,
    input  logic                               bank_select,
    output logic                               busy,
    output logic                               done,

    input  logic                               load_valid,
    output logic                               load_ready,
    input  logic                               load_operand_sel,
    input  logic [$clog2(ROWS_PER_ENGINE)-1:0] load_group_index,
    input  logic [$clog2(K_WORDS)-1:0]         load_addr_word,
    input  logic [GEMV_DATA_W-1:0]             load_data_low,

    input  logic                               read_req_valid,
    output logic                               read_req_ready,
    input  logic [$clog2(ROWS_PER_ENGINE)-1:0] read_req_row,

    output logic                               read_rsp_valid,
    input  logic                               read_rsp_ready,
    output logic [RESULT_W-1:0]                read_rsp_data,
    output logic [$clog2(ROWS_PER_ENGINE)-1:0] read_rsp_row,
    output logic                               read_rsp_error,

    output logic                               protocol_error
);

    localparam int RID_W   = $clog2(ROWS_PER_ENGINE);
    localparam int KAW_W   = $clog2(K_WORDS);
    localparam int KCNTR_W = $clog2(K_WORDS+1);
    localparam int DCNTR_W = $clog2(REDUCE_PIPE_STAGES+2);

    typedef enum logic [1:0] {
        ST_IDLE  = 2'd0,
        ST_RUN   = 2'd1,
        ST_DRAIN = 2'd2,
        ST_DONE  = 2'd3
    } st_e;

    st_e state;

    logic [KCNTR_W-1:0] issue_count;
    logic [DCNTR_W-1:0] drain_count;

    logic step_valid_dly;

    (* ram_style = "block" *) logic [GEMV_DATA_W-1:0] vector_mem [0:K_WORDS-1];
    logic [GEMV_DATA_W-1:0] vector_rd_data;

    logic signed [ACC_W-1:0] row_accum [0:ROWS_PER_ENGINE-1];
    logic row_accum_valid_pulse [0:ROWS_PER_ENGINE-1];

    logic [ROWS_PER_ENGINE-1:0] result_valid;

    logic load_fire;
    logic read_fire;
    logic start_accept;

    logic vector_load_legal;
    logic issue_en;

    logic req_pending;
    logic [RID_W-1:0] req_row_pending;
    logic req_err_pending;

    logic signed [ACC_W-1:0] selected_accum;

    logic row_sum_clear;

    assign busy = (state == ST_RUN) || (state == ST_DRAIN);
    assign done = (state == ST_DONE);

    assign load_ready = !busy;
    assign load_fire = load_valid && load_ready;

    assign vector_load_legal = (load_group_index == '0);

    assign start_accept = start && !busy && (bank_select == 1'b0);

    assign issue_en = (state == ST_RUN);

    assign read_req_ready = !req_pending && !read_rsp_valid;
    assign read_fire = read_req_valid && read_req_ready;

    assign row_sum_clear = start_accept && sum_clear;

    always_ff @(posedge clk) begin
        if (rst) begin
            state          <= ST_IDLE;
            issue_count    <= '0;
            drain_count    <= '0;
            step_valid_dly <= 1'b0;
            vector_rd_data <= '0;
            protocol_error <= 1'b0;
            result_valid   <= '0;

            req_pending    <= 1'b0;
            req_row_pending<= '0;
            req_err_pending<= 1'b0;

            read_rsp_valid <= 1'b0;
            read_rsp_data  <= '0;
            read_rsp_row   <= '0;
            read_rsp_error <= 1'b0;
        end else begin
            step_valid_dly <= issue_en;

            if (load_valid && busy) begin
                protocol_error <= 1'b1;
            end

            if (load_fire && !load_operand_sel && !vector_load_legal) begin
                protocol_error <= 1'b1;
            end

            if (start && (busy || (bank_select != 1'b0))) begin
                protocol_error <= 1'b1;
            end

            if (load_fire && !load_operand_sel && vector_load_legal) begin
                vector_mem[load_addr_word] <= load_data_low;
            end

            if (issue_en) begin
                vector_rd_data <= vector_mem[issue_count[KAW_W-1:0]];
            end

            case (state)
                ST_IDLE: begin
                    issue_count <= '0;
                    drain_count <= '0;
                    if (start_accept) begin
                        state <= ST_RUN;
                        if (sum_clear) begin
                            result_valid <= '0;
                        end
                    end
                end

                ST_RUN: begin
                    issue_count <= issue_count + KCNTR_W'(1);
                    if (issue_count == K_WORDS-1) begin
                        state       <= ST_DRAIN;
                        drain_count <= '0;
                    end
                end

                ST_DRAIN: begin
                    drain_count <= drain_count + DCNTR_W'(1);
                    if (drain_count == REDUCE_PIPE_STAGES) begin
                        state        <= ST_DONE;
                        result_valid <= {ROWS_PER_ENGINE{1'b1}};
                    end
                end

                ST_DONE: begin
                    if (start_accept) begin
                        state       <= ST_RUN;
                        issue_count <= '0;
                        drain_count <= '0;
                        if (sum_clear) begin
                            result_valid <= '0;
                        end
                    end
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase

            if (read_rsp_valid && read_rsp_ready) begin
                read_rsp_valid <= 1'b0;
            end

            if (read_fire) begin
                req_pending     <= 1'b1;
                req_row_pending <= read_req_row;
                req_err_pending <= busy || !result_valid[read_req_row];
            end

            if (req_pending) begin
                read_rsp_valid <= 1'b1;
                read_rsp_row   <= req_row_pending;
                read_rsp_error <= req_err_pending;
                read_rsp_data  <= {{(RESULT_W-ACC_W){selected_accum[ACC_W-1]}}, selected_accum};
                req_pending    <= 1'b0;
            end
        end
    end

    always_comb begin
        selected_accum = '0;
        for (int r = 0; r < ROWS_PER_ENGINE; r++) begin
            if (req_row_pending == r[RID_W-1:0]) begin
                selected_accum = row_accum[r];
            end
        end
    end

    genvar gr;
    generate
        for (gr = 0; gr < ROWS_PER_ENGINE; gr++) begin : g_rows
            logic row_w_wr_en;

            assign row_w_wr_en = load_fire && load_operand_sel && (load_group_index == gr[RID_W-1:0]);

            gemv_row_mac #(
                .LANES_PER_WORD(LANES_PER_WORD),
                .K_WORDS(K_WORDS),
                .GEMV_DATA_W(GEMV_DATA_W),
                .ACC_W(ACC_W),
                .REDUCE_PIPE_STAGES(REDUCE_PIPE_STAGES)
            ) u_row_mac (
                .clk(clk),
                .rst(rst),
                .w_wr_en(row_w_wr_en),
                .w_wr_addr(load_addr_word),
                .w_wr_data(load_data_low),
                .w_rd_en(issue_en),
                .w_rd_addr(issue_count[KAW_W-1:0]),
                .vec_word(vector_rd_data),
                .step_valid(step_valid_dly),
                .sum_clear(row_sum_clear),
                .accum_valid_out(row_accum_valid_pulse[gr]),
                .accum_value(row_accum[gr])
            );
        end
    endgenerate

endmodule
