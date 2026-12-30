module gemm_pe #(
    parameter int ACC_W = 48
) (
    input  logic clk,
    input  logic rst,
    input  logic clear_accum,
    input  logic valid_in,
    input  logic signed [15:0] a_in,
    input  logic signed [15:0] b_in,
    output logic signed [15:0] a_out,
    output logic signed [15:0] b_out,
    output logic valid_out,
    output logic signed [ACC_W-1:0] acc_out
);
    logic signed [31:0] mul_32;
    logic signed [ACC_W-1:0] mul_ext;
    logic signed [ACC_W-1:0] acc_r;

    always_comb begin
        mul_32  = a_in * b_in;
        mul_ext = {{(ACC_W-32){mul_32[31]}}, mul_32};
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            a_out     <= '0;
            b_out     <= '0;
            valid_out <= 1'b0;
            acc_r     <= '0;
        end else begin
            a_out     <= a_in;
            b_out     <= b_in;
            valid_out <= valid_in;

            if (clear_accum) begin
                acc_r <= '0;
            end else if (valid_in) begin
                acc_r <= acc_r + mul_ext;
            end
        end
    end

    assign acc_out = acc_r;

endmodule
