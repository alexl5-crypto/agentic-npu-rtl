// For a non-stalling systolic grid only. Both boundaries inject zeros during
// bubbles, and clear_acc precedes the first product after every invalidation.
module cp_wave_mac (
    input logic clk, clear_acc,
    input logic signed [15:0] a_in, b_in,
    output logic signed [15:0] a_out, b_out,
    output logic signed [47:0] acc_out
);
    wire signed [31:0] prod32 = a_in * b_in;
    wire signed [47:0] prod48 = {{16{prod32[31]}}, prod32};
    always_ff @(posedge clk) begin
        a_out <= a_in;
        b_out <= b_in;
        if (clear_acc) acc_out <= '0;
        else acc_out <= acc_out + prod48;
    end
endmodule
