from pathlib import Path
work=Path(__file__).resolve().parent
control=work.parents[2]/'controls/b0002-09-two-tower/rtl'
s=(control/'gemv_engine.sv').read_text()
s=s[:s.index('    always_comb begin')]+"""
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
"""
s=s.replace('drain_count == REDUCE_PIPE_STAGES','drain_count == DCNTR_W\'(REDUCE_PIPE_STAGES+1)').replace('    logic row_accum_valid_pulse [0:ROWS_PER_ENGINE-1];','')
(work/'rtl/gemv_engine.sv').write_text(s)
