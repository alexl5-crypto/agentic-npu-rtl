module compute_top #(
    parameter int NUM_CANDIDATES = 2,
    parameter int NUM_FEATURES   = 80,
    parameter int PAD_FEATURES   = 128,
    parameter int LANE_W         = 16,
    parameter int PROD_W         = 32,
    parameter int ACC_W          = 39,
    parameter int OUT_W          = 48,
    parameter int PIPE_LATENCY   = 8
) (
    input  logic                                   clk,
    input  logic                                   rst,
    input  logic                                   in_valid,
    input  logic [NUM_FEATURES*LANE_W-1:0]        q_flat,
    input  logic [NUM_CANDIDATES*NUM_FEATURES*LANE_W-1:0] keys_flat,
    input  logic [15:0]                            in_tag,
    output logic                                   out_valid,
    output logic [NUM_CANDIDATES*OUT_W-1:0]       out_sums,
    output logic [15:0]                            out_tag
);

    localparam int STAGES=16;
    logic [STAGES-1:0] valid;
    logic [15:0] tag [STAGES];
    always_ff @(posedge clk) begin
        if(rst) valid<='0;
        else valid<={valid[STAGES-2:0],in_valid};
        tag[0]<=in_tag;
        for(int k=1;k<STAGES;k++) tag[k]<=tag[k-1];
    end

    for(genvar j=0;j<2;j++) begin : head
        (* keep_hierarchy="yes" *) cp_p4_dot_core #(.LANES(80),.LINKS(6)) pipe (
            .clk,.a_flat(q_flat),.b_flat(keys_flat[j*1280+:1280]),
            .result(out_sums[j*48+:48]));
    end
    assign out_tag=tag[STAGES-1];
    assign out_valid=valid[STAGES-1] && !rst;
endmodule
