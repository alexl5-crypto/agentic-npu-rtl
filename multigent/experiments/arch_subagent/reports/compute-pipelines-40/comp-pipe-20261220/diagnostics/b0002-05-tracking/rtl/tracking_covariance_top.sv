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
    localparam int ENG_W  = (NUM_ENGINES>1)?$clog2(NUM_ENGINES):1;
    localparam int ROW_W  = (PE_ROWS>1)?$clog2(PE_ROWS):1;
    localparam int COL_W  = (PE_COLS>1)?$clog2(PE_COLS):1;
    localparam int ADDR_W = (MAX_K_SUPPORTED>1)?$clog2(MAX_K_SUPPORTED):1;

    logic [NUM_ENGINES-1:0] eng_busy;
    logic [NUM_ENGINES-1:0] eng_done;

    logic [NUM_ENGINES-1:0] load_fire_eng;
    logic [NUM_ENGINES-1:0] start_fire_eng;

    logic load_target_valid;
    logic load_target_busy;
    logic load_fire;
    logic start_fire;

    logic [NUM_ENGINES-1:0] eng_result_rd_en;
    logic [NUM_ENGINES*ROW_W-1:0] eng_result_row;
    logic [NUM_ENGINES*COL_W-1:0] eng_result_col;
    logic [NUM_ENGINES-1:0] eng_result_valid;
    logic signed [NUM_ENGINES*ACC_W-1:0] eng_result_data_bus;
    logic signed [ACC_W-1:0] eng_result_data_arr [0:NUM_ENGINES-1];

    logic err_sticky_r;
    logic load_field_illegal;
    logic start_field_illegal;

    integer i;
    always_comb begin
        load_target_valid = 1'b0;
        load_target_busy  = 1'b0;
        for (i = 0; i < NUM_ENGINES; i++) begin
            if (load_engine_id == i[ENG_W-1:0]) begin
                load_target_valid = 1'b1;
                load_target_busy  = eng_busy[i];
            end
        end
    end

    assign load_ready = load_target_valid && !load_target_busy;
    assign load_fire  = load_valid && load_ready;

    assign start_ready = ~(|(start_mask & eng_busy));
    assign start_fire  = start_valid && start_ready;

    generate
        genvar g;
        for (g = 0; g < NUM_ENGINES; g++) begin : G_TOP_ENG
            localparam int GI = g;
            assign load_fire_eng[g]  = load_fire  && (load_engine_id == GI[ENG_W-1:0]);
            assign start_fire_eng[g] = start_fire && start_mask[g];

            if ((NUM_ENGINES == 2) && (g == 0)) begin : G_ENG_SLR0
                (* keep_hierarchy = "yes", USER_SLR_ASSIGNMENT = "SLR0" *)
                gemm_engine #(
                    .PE_ROWS(PE_ROWS),
                    .PE_COLS(PE_COLS),
                    .PE_K(PE_K),
                    .MAX_K_SUPPORTED(MAX_K_SUPPORTED),
                    .OPERAND_BUFFERS(OPERAND_BUFFERS),
                    .LANES_PER_LOAD_BEAT(LANES_PER_LOAD_BEAT),
                    .ACC_W(ACC_W),
                    .MAC_PIPE_STAGES(MAC_PIPE_STAGES)
                ) u_gemm_engine (
                    .clk(clk),
                    .rst(rst),
                    .load_fire(load_fire_eng[g]),
                    .load_operand_sel(load_operand_sel),
                    .load_group_idx(load_group_idx),
                    .load_bank_sel(load_bank_sel),
                    .load_addr(load_addr),
                    .load_data(load_data),
                    .start_fire(start_fire_eng[g]),
                    .start_bank_a_sel(start_bank_a_sel[g]),
                    .start_bank_b_sel(start_bank_b_sel[g]),
                    .start_clear_accum(start_clear_accum),
                    .busy(eng_busy[g]),
                    .done(eng_done[g]),
                    .result_rd_en(eng_result_rd_en[g]),
                    .result_row(eng_result_row[g*ROW_W +: ROW_W]),
                    .result_col(eng_result_col[g*COL_W +: COL_W]),
                    .result_data(eng_result_data_arr[g]),
                    .result_valid(eng_result_valid[g])
                );
            end else if ((NUM_ENGINES == 2) && (g == 1)) begin : G_ENG_SLR1
                (* keep_hierarchy = "yes", USER_SLR_ASSIGNMENT = "SLR1" *)
                gemm_engine #(
                    .PE_ROWS(PE_ROWS),
                    .PE_COLS(PE_COLS),
                    .PE_K(PE_K),
                    .MAX_K_SUPPORTED(MAX_K_SUPPORTED),
                    .OPERAND_BUFFERS(OPERAND_BUFFERS),
                    .LANES_PER_LOAD_BEAT(LANES_PER_LOAD_BEAT),
                    .ACC_W(ACC_W),
                    .MAC_PIPE_STAGES(MAC_PIPE_STAGES)
                ) u_gemm_engine (
                    .clk(clk),
                    .rst(rst),
                    .load_fire(load_fire_eng[g]),
                    .load_operand_sel(load_operand_sel),
                    .load_group_idx(load_group_idx),
                    .load_bank_sel(load_bank_sel),
                    .load_addr(load_addr),
                    .load_data(load_data),
                    .start_fire(start_fire_eng[g]),
                    .start_bank_a_sel(start_bank_a_sel[g]),
                    .start_bank_b_sel(start_bank_b_sel[g]),
                    .start_clear_accum(start_clear_accum),
                    .busy(eng_busy[g]),
                    .done(eng_done[g]),
                    .result_rd_en(eng_result_rd_en[g]),
                    .result_row(eng_result_row[g*ROW_W +: ROW_W]),
                    .result_col(eng_result_col[g*COL_W +: COL_W]),
                    .result_data(eng_result_data_arr[g]),
                    .result_valid(eng_result_valid[g])
                );
            end else begin : G_ENG_UNCONSTRAINED
                (* keep_hierarchy = "yes" *)
                gemm_engine #(
                    .PE_ROWS(PE_ROWS),
                    .PE_COLS(PE_COLS),
                    .PE_K(PE_K),
                    .MAX_K_SUPPORTED(MAX_K_SUPPORTED),
                    .OPERAND_BUFFERS(OPERAND_BUFFERS),
                    .LANES_PER_LOAD_BEAT(LANES_PER_LOAD_BEAT),
                    .ACC_W(ACC_W),
                    .MAC_PIPE_STAGES(MAC_PIPE_STAGES)
                ) u_gemm_engine (
                    .clk(clk),
                    .rst(rst),
                    .load_fire(load_fire_eng[g]),
                    .load_operand_sel(load_operand_sel),
                    .load_group_idx(load_group_idx),
                    .load_bank_sel(load_bank_sel),
                    .load_addr(load_addr),
                    .load_data(load_data),
                    .start_fire(start_fire_eng[g]),
                    .start_bank_a_sel(start_bank_a_sel[g]),
                    .start_bank_b_sel(start_bank_b_sel[g]),
                    .start_clear_accum(start_clear_accum),
                    .busy(eng_busy[g]),
                    .done(eng_done[g]),
                    .result_rd_en(eng_result_rd_en[g]),
                    .result_row(eng_result_row[g*ROW_W +: ROW_W]),
                    .result_col(eng_result_col[g*COL_W +: COL_W]),
                    .result_data(eng_result_data_arr[g]),
                    .result_valid(eng_result_valid[g])
                );
            end

            assign eng_result_data_bus[g*ACC_W +: ACC_W] = eng_result_data_arr[g];
        end
    endgenerate

    result_read_mux #(
        .NUM_ENGINES(NUM_ENGINES),
        .PE_ROWS(PE_ROWS),
        .PE_COLS(PE_COLS),
        .ACC_W(ACC_W),
        .RESULT_DATA_W(RESULT_DATA_W)
    ) u_result_read_mux (
        .clk(clk),
        .rst(rst),
        .req_valid(result_req_valid),
        .req_ready(result_req_ready),
        .req_index(result_req_index),
        .eng_done(eng_done),
        .eng_result_data(eng_result_data_bus),
        .eng_result_valid(eng_result_valid),
        .eng_result_rd_en(eng_result_rd_en),
        .eng_result_row(eng_result_row),
        .eng_result_col(eng_result_col),
        .rsp_valid(result_rsp_valid),
        .rsp_ready(result_rsp_ready),
        .rsp_data(result_rsp_data),
        .rsp_error(result_rsp_error)
    );

    assign busy_mask = eng_busy;
    assign done_mask = eng_done;

    always_comb begin
        load_field_illegal = 1'b0;
        if (load_fire) begin
            if (!((load_operand_sel == 2'b00) || (load_operand_sel == 2'b01)))
                load_field_illegal = 1'b1;
            if ((OPERAND_BUFFERS == 1) && (load_bank_sel != 1'b0))
                load_field_illegal = 1'b1;
            if (load_addr >= ADDR_W'(PE_K))
                load_field_illegal = 1'b1;
        end
    end

    always_comb begin
        start_field_illegal = 1'b0;
        if (start_fire && (OPERAND_BUFFERS == 1)) begin
            if (|((start_bank_a_sel | start_bank_b_sel) & start_mask))
                start_field_illegal = 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            err_sticky_r <= 1'b0;
        end else begin
            if ((load_valid && (!load_target_valid || load_target_busy)) ||
                (start_valid && !start_ready) ||
                load_field_illegal ||
                start_field_illegal ||
                (result_rsp_valid && result_rsp_error)) begin
                err_sticky_r <= 1'b1;
            end
        end
    end

    assign error_sticky = err_sticky_r;

endmodule
