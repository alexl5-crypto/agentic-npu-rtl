module gemm_pe (
    input  logic clk,
    input  logic rst,
    input  logic signed [15:0] in_a,
    input  logic signed [15:0] in_b,
    input  logic in_valid,
    input  logic clear_accum,
    output logic signed [15:0] out_a,
    output logic signed [15:0] out_b,
    output logic out_valid,
    output logic signed [47:0] accum_out
);
    logic signed [31:0] prod_s32;
    logic signed [47:0] prod_s48;

    always_ff @(posedge clk) begin
        if (rst) begin
            out_a <= '0;
            out_b <= '0;
            out_valid <= 1'b0;
            accum_out <= '0;
        end else begin
            out_a <= in_a;
            out_b <= in_b;
            out_valid <= in_valid;

            if (clear_accum) begin
                accum_out <= '0;
            end else if (in_valid) begin
                prod_s32 = in_a * in_b;
                prod_s48 = {{16{prod_s32[31]}}, prod_s32};
                accum_out <= accum_out + prod_s48;
            end
        end
    end
endmodule
