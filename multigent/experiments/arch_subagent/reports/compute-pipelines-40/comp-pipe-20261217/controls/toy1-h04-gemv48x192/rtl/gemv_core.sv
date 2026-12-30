module gemv_core #(
    parameter int M = 48,
    parameter int LANES = 8
) (
    input  logic                       clk,
    input  logic                       rst,
    input  logic                       start_i,
    input  logic                       reduce_active_i,
    input  logic [M*128-1:0]           weights_block_i,
    input  logic [127:0]               vector_block_i,
    output logic signed [M*48-1:0]     row_values_o
);

    logic signed [47:0] acc [0:M-1];

    function automatic logic signed [47:0] dot8_sum (
        input logic [127:0] wblk,
        input logic [127:0] xblk
    );
        logic signed [47:0] sum;
        logic signed [31:0] prod;
        integer l;
        begin
            sum = 48'sd0;
            for (l = 0; l < LANES; l = l + 1) begin
                prod = $signed(wblk[l*16 +: 16]) * $signed(xblk[l*16 +: 16]);
                sum  = sum + {{16{prod[31]}}, prod};
            end
            dot8_sum = sum;
        end
    endfunction

    integer r;
    always_ff @(posedge clk) begin
        if (rst) begin
            for (r = 0; r < M; r = r + 1) begin
                acc[r] <= 48'sd0;
            end
        end else if (start_i) begin
            for (r = 0; r < M; r = r + 1) begin
                acc[r] <= 48'sd0;
            end
        end else if (reduce_active_i) begin
            for (r = 0; r < M; r = r + 1) begin
                acc[r] <= acc[r] + dot8_sum(weights_block_i[r*128 +: 128], vector_block_i);
            end
        end
    end

    genvar gr;
    generate
        for (gr = 0; gr < M; gr = gr + 1) begin : g_pack_rows
            assign row_values_o[gr*48 +: 48] = acc[gr];
        end
    endgenerate

endmodule
