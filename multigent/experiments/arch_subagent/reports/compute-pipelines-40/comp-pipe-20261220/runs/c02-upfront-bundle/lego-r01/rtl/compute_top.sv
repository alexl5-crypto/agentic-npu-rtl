module compute_top #(
    parameter int LANES = 96,
    parameter int HEADS = 4,
    parameter int ELEM_WIDTH = 16,
    parameter int PRODUCT_WIDTH = 32,
    parameter int SUM_WIDTH = 48,
    parameter int TAG_WIDTH = 16,
    parameter int PIPELINE_LATENCY_CYCLES = 10
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         in_valid,
    input  logic [LANES*ELEM_WIDTH-1:0]  q_flat,
    input  logic [HEADS*LANES*ELEM_WIDTH-1:0] keys_flat,
    input  logic [TAG_WIDTH-1:0]         in_tag,
    output logic                         out_valid,
    output logic [HEADS*SUM_WIDTH-1:0]   out_sums,
    output logic [TAG_WIDTH-1:0]         out_tag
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
        (* keep_hierarchy="yes" *) cp_p4_dot_core #(.LANES(96),.LINKS(6)) pipe (
            .clk,.a_flat(q_flat),.b_flat(keys_flat[j*1536+:1536]),
            .result(out_sums[j*48+:48]));
    end
    assign out_tag=tag[STAGES-1];
    assign out_valid=valid[STAGES-1] && !rst;
endmodule
