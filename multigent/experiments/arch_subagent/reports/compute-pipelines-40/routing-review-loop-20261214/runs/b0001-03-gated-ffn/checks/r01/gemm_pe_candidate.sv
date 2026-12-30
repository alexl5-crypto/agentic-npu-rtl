module gemm_pe_candidate #(
    parameter int ACC_W = 48
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic signed [15:0]      a_in,
    input  logic signed [15:0]      b_in,
    output logic signed [15:0]      a_out,
    output logic signed [15:0]      b_out,
    input  logic                    mac_en,
    input  logic                    clear_sum,
    output logic signed [ACC_W-1:0] sum_out
);

    logic signed [ACC_W-1:0] acc_q;
    logic signed [31:0]      prod32;
    logic signed [ACC_W-1:0] prod_ext;

    always_comb begin
        prod32   = a_in * b_in;
        prod_ext = {{(ACC_W-32){prod32[31]}}, prod32};
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            a_out <= '0;
            b_out <= '0;
            acc_q <= '0;
        end else begin
            a_out <= a_in;
            b_out <= b_in;
            if (clear_sum) acc_q <= '0;
            else if (mac_en) acc_q <= acc_q + prod_ext;
        end
    end

    assign sum_out = acc_q;

endmodule
