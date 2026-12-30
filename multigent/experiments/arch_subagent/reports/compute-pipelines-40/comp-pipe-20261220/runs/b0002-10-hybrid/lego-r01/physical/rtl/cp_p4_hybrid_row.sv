// One resident GEMV row. The registered multiplier inputs and product
// isolate both memory returns from the three carry-tree levels.
module cp_p4_hybrid_row (
    input logic clk,commit,first,
    input logic [127:0] weights, vector,
    output logic signed [47:0] result
);
    (* use_dsp="yes" *) logic signed [31:0] product [0:7];
    for (genvar j=0;j<8;j++) begin : lane
        logic signed [15:0] a,b;
        always_ff @(posedge clk) begin
            a <= weights[16*j+:16];
            b <= vector[16*j+:16];
            product[j] <= a*b;
        end
    end
    (* use_dsp="no" *) logic signed [32:0] pair_sum [0:3];
    (* use_dsp="no" *) logic signed [33:0] quad_sum [0:1];
    (* use_dsp="no" *) logic signed [34:0] group_sum;
    (* use_dsp="no" *) logic signed [47:0] sum;
    for (genvar p=0;p<4;p++) begin : pair
        always_ff @(posedge clk)
            pair_sum[p] <= 33'(product[2*p]) + 33'(product[2*p+1]);
    end
    for (genvar q=0;q<2;q++) begin : quad
        always_ff @(posedge clk)
            quad_sum[q] <= 34'(pair_sum[2*q]) + 34'(pair_sum[2*q+1]);
    end
    always_ff @(posedge clk) begin
        group_sum <= 35'(quad_sum[0]) + 35'(quad_sum[1]);
        if (commit)
            sum <= (first ? 48'sd0 : sum) + 48'(group_sum);
    end
    assign result=sum;
endmodule
