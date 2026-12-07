module top(input logic clk, input logic [6:0] index, output logic [47:0] response_data);
logic [47:0] accum [0:127]; integer r;
always_ff @(posedge clk) for(r=0;r<128;r=r+1) accum[r] <= accum[r] + 1'b1;
logic [47:0] selected_data, delayed_data;
always_comb selected_data = accum[index];
always_ff @(posedge clk) begin response_data <= selected_data; delayed_data <= response_data; end
endmodule
