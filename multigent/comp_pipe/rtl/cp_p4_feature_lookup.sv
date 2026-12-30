// One accepted operation each clock. The lower two logical bank bits extend
// the row number. One of 16 physical banks is updated on a load.
module cp_p4_feature_lookup (
 input logic clk,rst,load_valid, output logic load_ready,
 input logic [5:0] load_bank, input logic [7:0] load_addr, input logic [127:0] load_word,
 input logic qry_valid, output logic qry_ready,
 input logic [5:0] qry_bank, input logic [7:0] qry_addr, input logic [15:0] qry_tag,
 output logic out_valid, input logic out_ready,
 output logic [127:0] out_word, output logic [15:0] out_tag
);
    logic [4:0] pending;
    wire space;
    assign load_ready=!rst && pending==0;
    wire put=load_valid && load_ready;
    assign qry_ready=space && !put;
    wire take=qry_valid && qry_ready;
    wire pop=out_valid && out_ready;
    logic [5:0] valid;
    logic [15:0] tags[6];
    logic [3:0] sel[5];
    logic [9:0] row_q;
    logic [127:0] data_q;
    logic wr_q=0;
    always_ff @(posedge clk) begin
        if(rst) begin
            pending<=0;
            valid<='0;
        end else begin
            if(take && !pop) pending<=pending+1'b1;
            else if(pop && !take) pending<=pending-1'b1;
            valid<={valid[4:0],take};
        end
        // Never cancel a previously accepted load on a query flush.
        wr_q<=put;
        data_q<=load_word;
        row_q<=put ? {load_bank[1:0],load_addr} : {qry_bank[1:0],qry_addr};
        sel[0]<=put ? load_bank[5:2] : qry_bank[5:2];
        for(int k=1;k<5;k++) sel[k]<=sel[k-1];
        tags[0]<=qry_tag;
        for(int k=1;k<6;k++) tags[k]<=tags[k-1];
    end
    logic [127:0] candidates[16],partial[4],selected;
    for(genvar b=0;b<16;b++) begin : bank
        (* ram_style="block" *) logic [127:0] mem [0:1023];
        logic [9:0] address;
        logic [127:0] wdata,rd;
        logic we=0;
        always_ff @(posedge clk) begin
            we<=wr_q && sel[0]==b;
            address<=row_q;
            wdata<=data_q;
            if(we) mem[address]<=wdata;
            rd<=mem[address];
            candidates[b]<=rd;
        end
    end
    for(genvar g=0;g<4;g++)begin : groups
        always_ff @(posedge clk)
            partial[g]<=candidates[{2'(g),sel[3][1:0]}];
    end
    always_ff @(posedge clk) selected<=partial[sel[4][3:2]];
    cp_credit_sink #(.DATA_W(144),.DEPTH(16)) sink(
        .clk,.rst,.reserve_valid(qry_valid && !put),.reserve_ready(space),
        .result_valid(valid[5]),.result_data({tags[5],selected}),
        .out_valid,.out_ready,.out_data({out_tag,out_word}));
endmodule
