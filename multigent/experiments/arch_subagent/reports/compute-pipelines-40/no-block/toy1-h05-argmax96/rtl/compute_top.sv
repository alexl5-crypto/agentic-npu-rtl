module compute_top #(
    parameter int LANES = 96,
    parameter int VALUE_W = 16,
    parameter int TAG_W = 16,
    parameter int INDEX_W = 8,
    parameter int PIPE_STAGES = 7,
    parameter int OUT_FIFO_DEPTH = 16
) (
    input  logic                          clk,
    input  logic                          rst,
    input  logic                          in_valid,
    output logic                          in_ready,
    input  logic [LANES*VALUE_W-1:0]      values_flat,
    input  logic [TAG_W-1:0]              in_tag,
    output logic                          out_valid,
    input  logic                          out_ready,
    output logic signed [VALUE_W-1:0]     out_max,
    output logic [INDEX_W-1:0]            out_index,
    output logic [TAG_W-1:0]              out_tag
);

    logic                      pipe_out_valid;
    logic                      pipe_out_ready;
    logic signed [VALUE_W-1:0] pipe_out_max;
    logic [INDEX_W-1:0]        pipe_out_index;
    logic [TAG_W-1:0]          pipe_out_tag;

    argmax96_pipeline #(
        .LANES(LANES),
        .VALUE_W(VALUE_W),
        .TAG_W(TAG_W),
        .INDEX_W(INDEX_W),
        .PIPE_STAGES(PIPE_STAGES)
    ) u_argmax96_pipeline (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_values_flat(values_flat),
        .in_tag(in_tag),
        .out_valid(pipe_out_valid),
        .out_ready(pipe_out_ready),
        .out_max(pipe_out_max),
        .out_index(pipe_out_index),
        .out_tag(pipe_out_tag)
    );

    rv_result_fifo #(
        .VALUE_W(VALUE_W),
        .INDEX_W(INDEX_W),
        .TAG_W(TAG_W),
        .OUT_FIFO_DEPTH(OUT_FIFO_DEPTH)
    ) u_rv_result_fifo (
        .clk(clk),
        .rst(rst),
        .s_valid(pipe_out_valid),
        .s_ready(pipe_out_ready),
        .s_max(pipe_out_max),
        .s_index(pipe_out_index),
        .s_tag(pipe_out_tag),
        .m_valid(out_valid),
        .m_ready(out_ready),
        .m_max(out_max),
        .m_index(out_index),
        .m_tag(out_tag)
    );

endmodule
