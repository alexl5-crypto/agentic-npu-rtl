// One registered pairwise selection per level. Lower-numbered entries
// are the left child, so a hit on the left always wins. The caller reserves
// output capacity on admission. Payload is unspecified when valid is low.
module cp_p2_first_match_tree #(
    parameter int LANES=128, DATA_W=16, TAG_W=16,
    parameter int INDEX_W=LANES>1 ? $clog2(LANES) : 1
) (
    input logic clk, rst, in_valid,
    input logic [LANES-1:0] hits,
    input logic [LANES*DATA_W-1:0] data_flat,
    input logic [TAG_W-1:0] in_tag,
    output logic out_valid, out_hit,
    output logic [INDEX_W-1:0] out_index,
    output logic [DATA_W-1:0] out_data,
    output logic [TAG_W-1:0] out_tag
);
    localparam int LEVELS=$clog2(LANES), ITEM=1+INDEX_W+DATA_W;
    for(genvar l=0;l<=LEVELS;l++) begin : level
        localparam int N=((LANES-1)>>l)+1;
        wire [ITEM-1:0] value [0:N-1];
        wire valid;
        wire [TAG_W-1:0] tag;
        if(l==0) begin : leaves
            assign valid=in_valid;
            assign tag=in_tag;
            for(genvar p=0;p<N;p++) begin : leaf
                assign value[p]={hits[p],INDEX_W'(p),data_flat[p*DATA_W+:DATA_W]};
            end
        end else begin : pairs
            localparam int PREV=((LANES-1)>>(l-1))+1;
            logic v;
            logic [TAG_W-1:0] t;
            always_ff @(posedge clk) begin
                v<=!rst && level[l-1].valid;
                t<=level[l-1].tag;
            end
            assign valid=v;
            assign tag=t;
            for(genvar p=0;p<N;p++) begin : pair
                wire [ITEM-1:0] left=level[l-1].value[2*p];
                logic [ITEM-1:0] selected;
                if(2*p+1<PREV) begin : two
                    wire [ITEM-1:0] right=level[l-1].value[2*p+1];
                    always_ff @(posedge clk) selected<=left[ITEM-1]?left:right;
                end else begin : one
                    always_ff @(posedge clk) selected<=left;
                end
                assign value[p]=selected;
            end
        end
    end
    assign out_valid=!rst && level[LEVELS].valid;
    assign out_tag=level[LEVELS].tag;
    assign {out_hit,out_index,out_data}=level[LEVELS].value[0];
endmodule
