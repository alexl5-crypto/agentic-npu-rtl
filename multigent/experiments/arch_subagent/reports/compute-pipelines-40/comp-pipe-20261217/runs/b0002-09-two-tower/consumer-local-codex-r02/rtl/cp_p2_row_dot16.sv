module cp_p2_row_dot16 #(
    parameter int LANES = 16
) (
    input  logic                           clk,
    input  logic                           rst,
    input  logic                           en,
    input  logic signed [16*LANES-1:0]     vec_word,
    input  logic signed [16*LANES-1:0]     wgt_word,
    output logic                           out_valid,
    output logic signed [35:0]             partial_sum
);

    logic signed [15:0] vec_lane [0:LANES-1];
    logic signed [15:0] wgt_lane [0:LANES-1];

    // Weight stage aligns with the vector register in the engine's
    // cp_operand_broadcast. The group valid accompanies that vector.
    logic signed [15:0] wgt_op_s0 [0:LANES-1];

    // Explicit registered multiply stage
    (* use_dsp = "yes" *) logic signed [31:0] prod_s1 [0:LANES-1];

    // Balanced registered reduction tree
    (* use_dsp = "no" *) logic signed [32:0] sum_s2  [0:(LANES/2)-1];
    (* use_dsp = "no" *) logic signed [33:0] sum_s3  [0:(LANES/4)-1];
    (* use_dsp = "no" *) logic signed [34:0] sum_s4  [0:(LANES/8)-1];
    (* use_dsp = "no" *) logic signed [35:0] sum_s5;

    // Five stages from the staged operand group to the row partial sum.
    logic [4:0] valid_pipe;

    genvar i;
    generate
        for (i = 0; i < LANES; i++) begin : gen_lane_unpack
            assign vec_lane[i] = vec_word[i*16 +: 16];
            assign wgt_lane[i] = wgt_word[i*16 +: 16];
        end
    endgenerate

    integer k;
    always_ff @(posedge clk) begin
        if (rst)
            valid_pipe <= '0;
        else
            valid_pipe <= {valid_pipe[3:0], en};

        for (k = 0; k < LANES; k++) begin
            wgt_op_s0[k] <= wgt_lane[k];
        end

        // s1: registered products
        for (k = 0; k < LANES; k++) begin
            prod_s1[k] <= vec_lane[k] * wgt_op_s0[k];
        end

        // s2..s5: registered balanced tree
        for (k = 0; k < (LANES/2); k++) begin
            sum_s2[k] <= prod_s1[2*k] + prod_s1[2*k+1];
        end

        for (k = 0; k < (LANES/4); k++) begin
            sum_s3[k] <= sum_s2[2*k] + sum_s2[2*k+1];
        end

        for (k = 0; k < (LANES/8); k++) begin
            sum_s4[k] <= sum_s3[2*k] + sum_s3[2*k+1];
        end

        sum_s5 <= sum_s4[0] + sum_s4[1];
    end

    assign out_valid   = valid_pipe[4];
    assign partial_sum = sum_s5;

endmodule
