module compute_top #(
    parameter int LANES       = 128,
    parameter int IN_W        = 16,
    parameter int PROD_W      = 32,
    parameter int ACC_W       = 48,
    parameter int TAG_W       = 16,
    parameter int PIPE_STAGES = 8
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         in_valid,
    output logic                         in_ready,
    input  logic [LANES*IN_W-1:0]        a_flat,
    input  logic [LANES*IN_W-1:0]        b_flat,
    input  logic [TAG_W-1:0]             in_tag,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic signed [ACC_W-1:0]      out_sum,
    output logic [TAG_W-1:0]             out_tag
);

    localparam int STAGES=14;
    logic [STAGES-1:0] valid;
    logic [15:0] tag [STAGES];
    always_ff @(posedge clk) begin
        if(rst) valid<='0;
        else valid<={valid[STAGES-2:0],in_valid && in_ready};
        tag[0]<=in_tag;
        for(int k=1;k<STAGES;k++) tag[k]<=tag[k-1];
    end

    wire signed [47:0] sum;
    cp_p4_dot_core #(.LANES(128),.LINKS(4)) pipe(.clk,.a_flat,.b_flat,.result(sum));
    cp_credit_sink #(.DATA_W(64),.DEPTH(16)) sink (
        .clk,.rst,.reserve_valid(in_valid),.reserve_ready(in_ready),
        .result_valid(valid[STAGES-1]),.result_data({tag[STAGES-1],sum}),
        .out_valid,.out_ready,.out_data({out_tag,out_sum}));
endmodule
