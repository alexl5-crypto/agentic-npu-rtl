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
                    if (drain_count == DCNTR_W'(REDUCE_PIPE_STAGES+1)) begin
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


    localparam int GROUP_ROWS = 8;
    localparam int GROUPS = ROWS_PER_ENGINE/GROUP_ROWS;
    logic [GROUPS*GEMV_DATA_W-1:0] group_word;
    logic [GROUPS-1:0] group_valid;
    cp_operand_broadcast #(.WORD_W(GEMV_DATA_W),.GROUPS(GROUPS)) distribute (
        .clk, .rst, .in_valid(step_valid_dly), .in_word(vector_rd_data),
        .group_words(group_word), .group_valid(group_valid));

    // Commit one independently held sum per row. Clear can be registered
    // since the first real product needs seven more clocks to reach the sum.
    for (genvar g=0; g<GROUPS; g++) begin : rows
        (* equivalent_register_removal = "no" *) logic clear_q;
        always_ff @(posedge clk) clear_q <= !rst && row_sum_clear;
        for (genvar j=0; j<GROUP_ROWS; j++) begin : lane
            localparam int R=g*GROUP_ROWS+j;
            (* ram_style="block" *) logic [GEMV_DATA_W-1:0] weight_mem [0:K_WORDS-1];
            logic [GEMV_DATA_W-1:0] weight;
            logic signed [35:0] partial;
            logic valid;
            (* use_dsp="no" *) logic signed [ACC_W-1:0] acc;
            always_ff @(posedge clk) begin
                if (!rst && load_fire && load_operand_sel && load_group_index==RID_W'(R))
                    weight_mem[load_addr_word] <= load_data_low;
                if (issue_en) weight <= weight_mem[issue_count[KAW_W-1:0]];
                if (rst || clear_q) acc <= '0;
                else if (valid) acc <= acc + ACC_W'($signed(partial));
            end
            cp_p2_row_dot16 #(.LANES(LANES_PER_WORD)) dot (
                .clk, .rst, .en(group_valid[g]), .wgt_word(weight),
                .vec_word(group_word[g*GEMV_DATA_W +: GEMV_DATA_W]),
                .out_valid(valid), .partial_sum(partial));
            assign row_accum[R]=acc;
        end
    end
    // The public wrapper holds one request. Preserve its snapshot on an
    // accepted read even if the following launch clears the accumulators.
    logic signed [ACC_W-1:0] leaf [0:ROWS_PER_ENGINE/16-1];
    for (genvar i=0; i<ROWS_PER_ENGINE/16; i++) begin : result_groups
        always_ff @(posedge clk) leaf[i] <= row_accum[{(RID_W-4)'(i),read_req_row[3:0]}];
    end
    assign selected_accum=leaf[req_row_pending[RID_W-1:4]];
    if (LANES_PER_WORD!=16 || REDUCE_PIPE_STAGES!=5 || ROWS_PER_ENGINE!=128)
        initial $fatal(1,"This adapter requires the archived tower shape");
endmodule
