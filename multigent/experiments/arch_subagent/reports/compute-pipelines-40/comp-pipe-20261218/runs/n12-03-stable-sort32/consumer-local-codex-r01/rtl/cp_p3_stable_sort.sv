// Bitonic compare-exchange. Direction reverses the whole (key,source)
// tuple, so equal keys are restored to input order in the final merge.
module cp_p3_stable_sort #(
    parameter int LOG_N=5, KW=16, PW=16, TW=16,
    localparam int N=1<<LOG_N, S=LOG_N*(LOG_N+1)/2
)(
    input logic clk,rst,in_valid, output logic in_ready,
    input logic [N*KW-1:0] in_keys, input logic [N*PW-1:0] in_payloads,
    input logic [TW-1:0] in_tag,
    output logic out_valid,input logic out_ready,
    output logic [N*KW-1:0] out_keys,output logic [N*PW-1:0] out_payloads,
    output logic [TW-1:0] out_tag
);
    localparam int W=KW+LOG_N+PW;
    logic [W-1:0] word[0:S][0:N-1];
    logic [2*S:0] valid;
    logic [TW-1:0] tags[0:2*S];
    logic [N*KW-1:0] keys;
    logic [N*PW-1:0] payloads;
    for(genvar i=0;i<N;i++)begin: lane
        always_ff @(posedge clk)
            word[0][i]<={in_keys[i*KW+:KW],LOG_N'(i),in_payloads[i*PW+:PW]};
        assign keys[i*KW+:KW]=word[S][i][W-1-:KW];
        assign payloads[i*PW+:PW]=word[S][i][0+:PW];
    end
    for(genvar k=1;k<=LOG_N;k++)begin: merge
        for(genvar j=0;j<k;j++)begin: level
            localparam int L=(k-1)*k/2+j;
            localparam int D=1<<(k-1-j);
            for(genvar i=0;i<N;i++)begin: pair
                if((i & D)==0) begin: lower
                    localparam bit DESC=(i & (1<<k))!=0;
                    logic swap;
                    logic [W-1:0] x,y;
                    always_ff @(posedge clk)begin
                        swap<=DESC ^ (word[L][i][W-1:PW]>word[L][i+D][W-1:PW]);
                        x<=word[L][i]; y<=word[L][i+D];
                        word[L+1][i]<=swap?y:x;
                        word[L+1][i+D]<=swap?x:y;
                    end
                end
            end
        end
    end
    always_ff @(posedge clk) begin
        valid<=rst?'0:{valid[2*S-1:0],in_valid && in_ready};
        tags[0]<=in_tag;
        for(int i=1;i<=2*S;i++)tags[i]<=tags[i-1];
    end
    cp_credit_sink #(.DATA_W(TW+N*(KW+PW)),.DEPTH(64)) replies(
        .clk,.rst,.reserve_valid(in_valid),.reserve_ready(in_ready),
        .result_valid(valid[2*S]),.result_data({tags[2*S],keys,payloads}),
        .out_valid,.out_ready,.out_data({out_tag,out_keys,out_payloads}));
endmodule
