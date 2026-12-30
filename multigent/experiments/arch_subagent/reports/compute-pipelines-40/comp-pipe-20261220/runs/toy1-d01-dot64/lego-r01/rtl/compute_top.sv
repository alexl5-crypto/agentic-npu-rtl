module compute_top #(
    parameter int LANE_COUNT  = 64,
    parameter int LANE_WIDTH  = 16,
    parameter int TAG_WIDTH   = 12,
    parameter int SUM_WIDTH   = 48,
    parameter int PIPE_STAGES = 8
) (
    input  logic                                clk,
    input  logic                                rst,
    input  logic                                in_valid,
    output logic                                in_ready,
    input  logic [LANE_COUNT*LANE_WIDTH-1:0]    a_flat,
    input  logic [LANE_COUNT*LANE_WIDTH-1:0]    b_flat,
    input  logic [TAG_WIDTH-1:0]                in_tag,
    output logic                                out_valid,
    input  logic                                out_ready,
    output logic signed [SUM_WIDTH-1:0]         out_sum,
    output logic [TAG_WIDTH-1:0]                out_tag
);

    localparam int STAGES=14;
    logic [STAGES-1:0] valid;
    logic [11:0] tag [STAGES];
    always_ff @(posedge clk) begin
        if(rst) valid<='0;
        else valid<={valid[STAGES-2:0],in_valid && in_ready};
        tag[0]<=in_tag;
        for(int k=1;k<STAGES;k++) tag[k]<=tag[k-1];
    end

    wire signed [47:0] sum;
    cp_p4_dot_core #(.LANES(64),.LINKS(5)) pipe(.clk,.a_flat,.b_flat,.result(sum));
    cp_credit_sink #(.DATA_W(60),.DEPTH(16)) sink (
        .clk,.rst,.reserve_valid(in_valid),.reserve_ready(in_ready),
        .result_valid(valid[STAGES-1]),.result_data({tag[STAGES-1],sum}),
        .out_valid,.out_ready,.out_data({out_tag,out_sum}));
endmodule
