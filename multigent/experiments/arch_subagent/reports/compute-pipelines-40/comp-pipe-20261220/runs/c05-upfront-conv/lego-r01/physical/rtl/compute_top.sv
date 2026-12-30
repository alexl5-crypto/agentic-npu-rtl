module compute_top #(
    parameter int TAP_COUNT            = 7,
    parameter int CHANNEL_COUNT        = 16,
    parameter int FILTER_COUNT         = 4,
    parameter int LANE_COUNT           = 112,
    parameter int REDUCTION_LEAF_COUNT = 128,
    parameter int MAX_PUBLIC_LATENCY   = 16
) (
    input  logic         clk,
    input  logic         rst,
    input  logic         in_valid,
    input  logic [1791:0] q_flat,
    input  logic [7167:0] keys_flat,
    input  logic [15:0]  in_tag,
    output logic         out_valid,
    output logic [191:0] out_sums,
    output logic [15:0]  out_tag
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

    for(genvar j=0;j<4;j++) begin : head
        (* keep_hierarchy="yes" *) cp_p4_dot_core #(.LANES(112),.LINKS(6)) pipe (
            .clk,.a_flat(q_flat),.b_flat(keys_flat[j*1792+:1792]),
            .result(out_sums[j*48+:48]));
    end
    assign out_tag=tag[STAGES-1];
    assign out_valid=valid[STAGES-1] && !rst;
endmodule
