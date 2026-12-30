module compute_top #(
    parameter int WIDTH              = 32,
    parameter int HEIGHT             = 32,
    parameter int PIXEL_W            = 8,
    parameter int TAG_W              = 16,
    parameter int FIFO_DEPTH         = 16,
    parameter int PIXELS_PER_FRAME   = 1024,
    parameter int OUTPUTS_PER_FRAME  = 900
) (
    input  logic                 clk,
    input  logic                 rst,
    input  logic                 start_valid,
    output logic                 start_ready,
    input  logic [TAG_W-1:0]     frame_tag,
    output logic                 busy,
    input  logic                 in_valid,
    output logic                 in_ready,
    input  logic [PIXEL_W-1:0]   in_pixel,
    output logic                 out_valid,
    input  logic                 out_ready,
    output logic [11:0]          out_sum,
    output logic [4:0]           out_row,
    output logic [4:0]           out_col,
    output logic [TAG_W-1:0]     out_frame_tag
);

    cp_window_sum3x3 #(
        .WIDTH(WIDTH),
        .HEIGHT(HEIGHT),
        .PIXEL_W(PIXEL_W),
        .TAG_W(TAG_W),
        .FIFO_DEPTH(FIFO_DEPTH)
    ) u_cp_window_sum3x3 (
        .clk(clk),
        .rst(rst),
        .start_valid(start_valid),
        .start_ready(start_ready),
        .frame_tag(frame_tag),
        .busy(busy),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_pixel(in_pixel),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_sum(out_sum),
        .out_row(out_row),
        .out_col(out_col),
        .out_frame_tag(out_frame_tag)
    );

endmodule
