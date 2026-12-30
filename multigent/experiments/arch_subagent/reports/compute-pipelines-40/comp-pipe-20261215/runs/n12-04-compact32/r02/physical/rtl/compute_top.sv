module compute_top #(
    parameter int LANES      = 32,
    parameter int LANE_W     = 32,
    parameter int TAG_W      = 16,
    parameter int COUNT_W    = $clog2(LANES+1),
    parameter int FIFO_DEPTH = 32
) (
    input  logic           clk,
    input  logic           rst,
    input  logic           in_valid,
    output logic           in_ready,
    input  logic [1023:0]  in_data,
    input  logic [31:0]    in_keep,
    input  logic [15:0]    in_tag,
    output logic           out_valid,
    input  logic           out_ready,
    output logic [1023:0]  out_data,
    output logic [5:0]     out_count,
    output logic [15:0]    out_tag
);

    cp_compact_tree #(
        .LANES(LANES),
        .LANE_W(LANE_W),
        .TAG_W(TAG_W),
        .COUNT_W(COUNT_W),
        .FIFO_DEPTH(FIFO_DEPTH)
    ) u_compact (
        .clk      (clk),
        .rst      (rst),
        .in_valid (in_valid),
        .in_ready (in_ready),
        .in_data  (in_data),
        .in_keep  (in_keep),
        .in_tag   (in_tag),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data (out_data),
        .out_count(out_count),
        .out_tag  (out_tag)
    );

endmodule
