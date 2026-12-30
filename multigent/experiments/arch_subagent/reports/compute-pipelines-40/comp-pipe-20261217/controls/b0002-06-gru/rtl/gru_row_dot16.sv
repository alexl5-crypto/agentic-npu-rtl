module gru_row_dot16 #(
    parameter int LANES = 16
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    in_valid,
    input  logic [255:0]            vec_word,
    input  logic [255:0]            wgt_word,
    output logic                    out_valid,
    output logic signed [35:0]      partial_sum
);

    logic signed [15:0] vec_lane [0:LANES-1];
    logic signed [15:0] wgt_lane [0:LANES-1];
    logic signed [31:0] prod_reg [0:LANES-1];

    logic               valid_s1;
    logic               valid_s2;
    logic signed [35:0] reduce_sum_comb;
    logic signed [35:0] partial_sum_reg;

    integer i;

    always_comb begin
        for (int l = 0; l < LANES; l++) begin
            vec_lane[l] = $signed(vec_word[(l*16) +: 16]);
            wgt_lane[l] = $signed(wgt_word[(l*16) +: 16]);
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_s1 <= 1'b0;
        end else begin
            valid_s1 <= in_valid;
            if (in_valid) begin
                for (i = 0; i < LANES; i++) begin
                    prod_reg[i] <= vec_lane[i] * wgt_lane[i];
                end
            end
        end
    end

    always_comb begin
        reduce_sum_comb = '0;
        for (int l = 0; l < LANES; l++) begin
            reduce_sum_comb = reduce_sum_comb + $signed({{4{prod_reg[l][31]}}, prod_reg[l]});
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_s2 <= 1'b0;
            partial_sum_reg <= '0;
        end else begin
            valid_s2 <= valid_s1;
            if (valid_s1) begin
                partial_sum_reg <= reduce_sum_comb;
            end
        end
    end

    assign out_valid = valid_s2;
    assign partial_sum = partial_sum_reg;

endmodule
