// Radix-16, three registered selection levels for up to 4096 retained
// signed words. One outstanding response is reserved by the caller. The
// payload can flow through the internal stages without any global CE.
module cp_p3_stereo_readout #(parameter int COUNT=2240) (
    input logic clk,rst,read_fire,
    input logic [11:0] read_index,
    input logic [47:0] words [0:COUNT-1],
    output logic response_valid,
    input logic response_ready,
    output logic [63:0] response
);
    localparam int LEAVES=(COUNT+15)/16;
    localparam int GROUPS=(LEAVES+15)/16;
    logic [11:0] addr;
    logic [7:0] high;
    logic [3:0] last;
    logic [2:0] valid;
    logic [47:0] leaf [0:LEAVES-1];
    logic [47:0] group_word [0:GROUPS-1];
    logic [47:0] held;
    wire [47:0] final_candidates [0:15];
    always_ff @(posedge clk) begin
        if(read_fire) addr<=read_index;
        high<=addr[11:4];
        last<=high[7:4];
        if(rst) begin
            valid<=0;
            response_valid<=0;
        end else begin
            valid<={valid[1:0],read_fire};
            if(valid[2]) response_valid<=1;
            else if(response_ready) response_valid<=0;
        end
        if(valid[2]) held<=final_candidates[last];
    end
    assign response={{16{held[47]}},held};
    for(genvar i=0;i<LEAVES;i++) begin : leaf_mux
        wire [47:0] options [0:15];
        for(genvar j=0;j<16;j++) begin : choice
            if(16*i+j<COUNT) assign options[j]=words[16*i+j];
            else assign options[j]=0;
        end
        always_ff @(posedge clk) leaf[i]<=options[addr[3:0]];
    end
    for(genvar i=0;i<GROUPS;i++) begin : middle_mux
        wire [47:0] options [0:15];
        for(genvar j=0;j<16;j++) begin : choice
            if(16*i+j<LEAVES) assign options[j]=leaf[16*i+j];
            else assign options[j]=0;
        end
        always_ff @(posedge clk) group_word[i]<=options[high[3:0]];
    end
    for(genvar i=0;i<16;i++) begin : root_mux
        if(i<GROUPS) assign final_candidates[i]=group_word[i];
        else assign final_candidates[i]=0;
    end
endmodule
