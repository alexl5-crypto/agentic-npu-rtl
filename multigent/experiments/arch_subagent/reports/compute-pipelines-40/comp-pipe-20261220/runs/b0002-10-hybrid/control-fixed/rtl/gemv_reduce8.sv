module gemv_reduce8 (
    input  logic clk,
    input  logic rst,
    input  logic in_valid,
    input  logic signed [31:0] prod0,
    input  logic signed [31:0] prod1,
    input  logic signed [31:0] prod2,
    input  logic signed [31:0] prod3,
    input  logic signed [31:0] prod4,
    input  logic signed [31:0] prod5,
    input  logic signed [31:0] prod6,
    input  logic signed [31:0] prod7,
    output logic sum_valid,
    output logic signed [34:0] sum_out
);
    (* use_dsp = "no" *) logic signed [32:0] s01, s23, s45, s67;
    (* use_dsp = "no" *) logic signed [33:0] s0123, s4567;
    logic v1, v2;

    always_ff @(posedge clk) begin
        s01 <= prod0 + prod1;
        s23 <= prod2 + prod3;
        s45 <= prod4 + prod5;
        s67 <= prod6 + prod7;
        v1 <= rst ? 1'b0 : in_valid;

        s0123 <= s01 + s23;
        s4567 <= s45 + s67;
        v2 <= rst ? 1'b0 : v1;

        sum_out <= s0123 + s4567;
        sum_valid <= rst ? 1'b0 : v2;
    end
endmodule
