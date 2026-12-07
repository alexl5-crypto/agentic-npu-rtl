module top(input logic clk, input logic [6:0] index, output logic [47:0] response_data);
logic [47:0] accum [0:127]; integer r;
always_ff @(posedge clk) for(r=0;r<128;r=r+1) accum[r] <= accum[r] + 1'b1;
logic [47:0] local_data [0:15], local_reg [0:15]; logic [3:0] group_index; integer g,k;
always_comb for(g=0;g<16;g=g+1) begin
 local_data[g]='0; for(k=0;k<8;k=k+1) if(index[2:0]==k) local_data[g]=accum[g*8+k];
end
always_ff @(posedge clk) begin
 for(g=0;g<16;g=g+1) local_reg[g] <= local_data[g];
 group_index <= index[6:3]; response_data <= local_reg[group_index];
end
endmodule
