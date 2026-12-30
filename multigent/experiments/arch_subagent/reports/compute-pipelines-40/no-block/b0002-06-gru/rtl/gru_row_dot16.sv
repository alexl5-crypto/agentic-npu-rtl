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

    logic signed [35:0] prod_ext [0:LANES-1];
    (* use_dsp = "no" *) logic signed [35:0] sum_l1 [0:(LANES/2)-1];
    (* use_dsp = "no" *) logic signed [35:0] sum_l2 [0:(LANES/4)-1];
    (* use_dsp = "no" *) logic signed [35:0] sum_l3 [0:(LANES/8)-1];
    (* use_dsp = "no" *) logic signed [35:0] reduce_sum_tree;

    logic               valid_s1;
    logic               valid_s2;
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

    generate
        genvar g;
        for (g = 0; g < LANES; g++) begin : g_ext
            assign prod_ext[g] = {{4{prod_reg[g][31]}}, prod_reg[g]};
        end
        for (g = 0; g < (LANES/2); g++) begin : g_l1
            assign sum_l1[g] = prod_ext[2*g] + prod_ext[(2*g)+1];
        end
        for (g = 0; g < (LANES/4); g++) begin : g_l2
            assign sum_l2[g] = sum_l1[2*g] + sum_l1[(2*g)+1];
        end
        for (g = 0; g < (LANES/8); g++) begin : g_l3
            assign sum_l3[g] = sum_l2[2*g] + sum_l2[(2*g)+1];
        end
    endgenerate

    assign reduce_sum_tree = sum_l3[0] + sum_l3[1];

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_s2 <= 1'b0;
            partial_sum_reg <= '0;
        end else begin
            valid_s2 <= valid_s1;
            if (valid_s1) begin
                partial_sum_reg <= reduce_sum_tree;
            end
        end
    end

    assign out_valid = valid_s2;
    assign partial_sum = partial_sum_reg;

endmodule
