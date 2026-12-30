module result_read_mux #(
    parameter int NUM_ENGINES   = 2,
    parameter int PE_ROWS       = 48,
    parameter int PE_COLS       = 48,
    parameter int ACC_W         = 48,
    parameter int RESULT_DATA_W = 64
) (
    input  logic clk,
    input  logic rst,
    input  logic req_valid,
    output logic req_ready,
    input  logic [15:0] req_index,
    input  logic [NUM_ENGINES-1:0] eng_done,
    input  logic signed [NUM_ENGINES*ACC_W-1:0] eng_result_data,
    input  logic [NUM_ENGINES-1:0] eng_result_valid,
    output logic [NUM_ENGINES-1:0] eng_result_rd_en,
    output logic [NUM_ENGINES*((PE_ROWS>1)?$clog2(PE_ROWS):1)-1:0] eng_result_row,
    output logic [NUM_ENGINES*((PE_COLS>1)?$clog2(PE_COLS):1)-1:0] eng_result_col,
    output logic rsp_valid,
    input  logic rsp_ready,
    output logic [RESULT_DATA_W-1:0] rsp_data,
    output logic rsp_error
);
    localparam int ENG_W = (NUM_ENGINES>1)?$clog2(NUM_ENGINES):1;
    localparam int ROW_W = (PE_ROWS>1)?$clog2(PE_ROWS):1;
    localparam int COL_W = (PE_COLS>1)?$clog2(PE_COLS):1;

    logic [NUM_ENGINES-1:0] eng_result_rd_en_r;
    logic [NUM_ENGINES*ROW_W-1:0] eng_result_row_r;
    logic [NUM_ENGINES*COL_W-1:0] eng_result_col_r;

    logic pending_valid;
    logic [ENG_W-1:0] pending_eng;

    logic rsp_valid_r;
    logic [RESULT_DATA_W-1:0] rsp_data_r;
    logic rsp_error_r;

    logic req_fire;
    logic [ENG_W-1:0] req_eng;
    logic [5:0] req_row6, req_col6;
    logic req_low_ok, req_eng_ok, req_row_ok, req_col_ok, req_done_ok, req_legal;

    logic signed [ACC_W-1:0] pending_sel_data;

    integer i;

    always_comb begin
        req_eng    = '0;
        req_eng[0] = req_index[15];
        req_row6   = req_index[14:9];
        req_col6   = req_index[8:3];

        req_low_ok  = (req_index[2:0] == 3'b000);
        req_eng_ok  = (req_eng < NUM_ENGINES);
        req_row_ok  = (req_row6 < PE_ROWS);
        req_col_ok  = (req_col6 < PE_COLS);
        req_done_ok = req_eng_ok ? eng_done[req_eng] : 1'b0;
        req_legal   = req_low_ok && req_eng_ok && req_row_ok && req_col_ok && req_done_ok;
    end

    assign req_ready = (!rst) && (!pending_valid) && (!rsp_valid_r);
    assign req_fire  = req_valid && req_ready;

    always_comb begin
        pending_sel_data = '0;
        for (i = 0; i < NUM_ENGINES; i++) begin
            if (pending_eng == i[ENG_W-1:0])
                pending_sel_data = eng_result_data[i*ACC_W +: ACC_W];
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            eng_result_rd_en_r <= '0;
            eng_result_row_r   <= '0;
            eng_result_col_r   <= '0;

            pending_valid <= 1'b0;
            pending_eng   <= '0;

            rsp_valid_r <= 1'b0;
            rsp_data_r  <= '0;
            rsp_error_r <= 1'b0;
        end else begin
            eng_result_rd_en_r <= '0;

            if (rsp_valid_r && rsp_ready)
                rsp_valid_r <= 1'b0;

            if (req_fire) begin
                if (req_legal) begin
                    pending_valid <= 1'b1;
                    pending_eng   <= req_eng;

                    eng_result_rd_en_r[req_eng] <= 1'b1;
                    eng_result_row_r[req_eng*ROW_W +: ROW_W] <= req_row6[ROW_W-1:0];
                    eng_result_col_r[req_eng*COL_W +: COL_W] <= req_col6[COL_W-1:0];
                end else begin
                    pending_valid <= 1'b0;
                    rsp_valid_r   <= 1'b1;
                    rsp_error_r   <= 1'b1;
                    rsp_data_r    <= '0;
                end
            end else if (pending_valid && !rsp_valid_r && eng_result_valid[pending_eng]) begin
                pending_valid <= 1'b0;
                rsp_valid_r   <= 1'b1;
                rsp_error_r   <= 1'b0;
                rsp_data_r    <= {{(RESULT_DATA_W-ACC_W){pending_sel_data[ACC_W-1]}}, pending_sel_data};
            end
        end
    end

    assign eng_result_rd_en = eng_result_rd_en_r;
    assign eng_result_row   = eng_result_row_r;
    assign eng_result_col   = eng_result_col_r;

    assign rsp_valid = rsp_valid_r;
    assign rsp_data  = rsp_data_r;
    assign rsp_error = rsp_error_r;

endmodule
