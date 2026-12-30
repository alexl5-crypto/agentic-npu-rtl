// Eight independent dot products process one atomic beat.  Each tree reserves
// one entry in an identically scheduled result queue and retires in lockstep.
module cp_p3_fir_bank #(
    parameter int CHANNELS=8, TAPS=32, W=16, TAG=16, ACC=48
)(
    input logic clk,rst,in_valid,output logic in_ready,
    input logic [W*CHANNELS-1:0] in_samples,
    input logic [W*TAPS-1:0] in_coeffs,
    input logic [TAG-1:0] in_tag,
    output logic out_valid,input logic out_ready,
    output logic [ACC*CHANNELS-1:0] out_samples,
    output logic [TAG-1:0] out_tag
);
    wire [CHANNELS-1:0] space,valid;
    wire [TAG-1:0] tags[CHANNELS];
    assign in_ready = &space;
    assign out_valid = &valid;
    assign out_tag = tags[0];
    wire take = in_ready && in_valid;
    // History RAM has no reset. Mask the corresponding coefficients until
    // their samples have been written since the most recent reset.
    logic [TAPS-2:0] history_live;
    always_ff @(posedge clk) begin
        if(rst) history_live <= '0;
        else if(take) history_live <= {history_live[TAPS-3:0],1'b1};
    end
    wire [W*TAPS-1:0] coeff;
    assign coeff[0+:W]=in_coeffs[0+:W];
    for(genvar i=1;i<TAPS;i++)
        assign coeff[W*i+:W]=history_live[i-1]?in_coeffs[W*i+:W]:'0;
    for(genvar c=0;c<CHANNELS;c++) begin : channel
        wire [W-1:0] current_sample=in_samples[c*W+:W];
        logic [W*(TAPS-1)-1:0] history;
        always_ff @(posedge clk) if(take)
            history<={history[W*(TAPS-2)-1:0],current_sample};
        cp_p2_dot_tree #(.LANES(TAPS),.ELEM_W(W),.TAG_W(TAG),.SUM_W(ACC),.DEPTH(16)) tree(
            .clk,.rst,.in_valid(take),.in_ready(space[c]),.in_tag,
            .a_flat({history,current_sample}),.b_flat(coeff),
            .out_valid(valid[c]),.out_ready(out_valid && out_ready),
            .out_sum(out_samples[ACC*c+:ACC]),.out_tag(tags[c]));
    end
endmodule
