module compute_top #(
    parameter int FEATURE_COUNT = 96,
    parameter int LANE_WIDTH    = 16,
    parameter int TAG_WIDTH     = 16,
    parameter int SUM_WIDTH     = 48,
    parameter int PIPE_STAGES   = 8
) (
    input  logic                                 clk,
    input  logic                                 rst,
    input  logic                                 in_valid,
    output logic                                 in_ready,
    input  logic [FEATURE_COUNT*LANE_WIDTH-1:0] a_flat,
    input  logic [FEATURE_COUNT*LANE_WIDTH-1:0] b_flat,
    input  logic [TAG_WIDTH-1:0]                in_tag,
    output logic                                 out_valid,
    input  logic                                 out_ready,
    output logic signed [SUM_WIDTH-1:0]         out_sum,
    output logic [TAG_WIDTH-1:0]                out_tag
);

    cp_p2_dot_tree #(.LANES(FEATURE_COUNT),.ELEM_W(LANE_WIDTH),
        .TAG_W(TAG_WIDTH),.SUM_W(SUM_WIDTH),.DEPTH(16),.REGISTER_LINKS(0)) core (.*);

endmodule
