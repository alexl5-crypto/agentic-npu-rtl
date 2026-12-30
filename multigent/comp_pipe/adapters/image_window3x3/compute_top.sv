module compute_top #(
    parameter int P_FRAME_ROWS   = 32,
    parameter int P_FRAME_COLS   = 32,
    parameter int P_CENTER_ROWS  = 30,
    parameter int P_CENTER_COLS  = 30,
    parameter int P_PIXEL_WIDTH  = 8,
    parameter int P_SUM_WIDTH    = 12,
    parameter int P_TAG_WIDTH    = 16,
    parameter int P_COORD_WIDTH  = 5
) (
    input  logic                       clk,
    input  logic                       rst,
    input  logic                       start_valid,
    output logic                       start_ready,
    input  logic [P_TAG_WIDTH-1:0]     frame_tag,
    output logic                       busy,
    input  logic                       in_valid,
    output logic                       in_ready,
    input  logic [P_PIXEL_WIDTH-1:0]   in_pixel,
    output logic                       out_valid,
    input  logic                       out_ready,
    output logic [P_SUM_WIDTH-1:0]     out_sum,
    output logic [P_COORD_WIDTH-1:0]   out_row,
    output logic [P_COORD_WIDTH-1:0]   out_col,
    output logic [P_TAG_WIDTH-1:0]     out_frame_tag
);
    logic [$clog2(P_FRAME_ROWS)-1:0] core_row;
    logic [$clog2(P_FRAME_COLS)-1:0] core_col;
    logic [P_PIXEL_WIDTH+3:0] core_sum;

    assign out_row = P_COORD_WIDTH'(core_row);
    assign out_col = P_COORD_WIDTH'(core_col);
    assign out_sum = P_SUM_WIDTH'(core_sum);

    cp_window_sum3x3 #(
        .WIDTH(P_FRAME_COLS),
        .HEIGHT(P_FRAME_ROWS),
        .PIXEL_W(P_PIXEL_WIDTH),
        .TAG_W(P_TAG_WIDTH)
    ) window_sum (
        .clk, .rst, .start_valid, .start_ready, .frame_tag, .busy,
        .in_valid, .in_ready, .in_pixel,
        .out_valid, .out_ready, .out_sum(core_sum), .out_row(core_row),
        .out_col(core_col), .out_frame_tag
    );
endmodule
