module lane16_dot_reduce #(
    parameter int LANES = 16
) (
    input  logic                              clk,
    input  logic                              en,
    input  logic signed [16*LANES-1:0]        a_vec,
    input  logic signed [16*LANES-1:0]        b_vec,
    output logic signed [32+$clog2(LANES)-1:0] sum_out,
    output logic                              sum_valid
);

    localparam int SUM_W = 32 + $clog2(LANES);

    (* use_dsp = "yes" *) logic signed [31:0] mul_s0 [0:LANES-1];
    (* use_dsp = "no"  *) logic signed [32:0] sum_s1 [0:(LANES/2)-1];
    (* use_dsp = "no"  *) logic signed [33:0] sum_s2 [0:(LANES/4)-1];
    (* use_dsp = "no"  *) logic signed [34:0] sum_s3 [0:(LANES/8)-1];

    logic v_s0, v_s1, v_s2, v_s3;

    integer i;

    // Stage 0: 16 signed multipliers (DSP inference target)
    always_ff @(posedge clk) begin
        v_s0 <= en;
        for (i = 0; i < LANES; i++) begin
            mul_s0[i] <= $signed(a_vec[i*16 +: 16]) * $signed(b_vec[i*16 +: 16]);
        end
    end

    // Stage 1: 16 -> 8
    always_ff @(posedge clk) begin
        v_s1 <= v_s0;
        for (i = 0; i < (LANES/2); i++) begin
            sum_s1[i] <=
                $signed({mul_s0[2*i][31],   mul_s0[2*i]}) +
                $signed({mul_s0[2*i+1][31], mul_s0[2*i+1]});
        end
    end

    // Stage 2: 8 -> 4
    always_ff @(posedge clk) begin
        v_s2 <= v_s1;
        for (i = 0; i < (LANES/4); i++) begin
            sum_s2[i] <=
                $signed({sum_s1[2*i][32],   sum_s1[2*i]}) +
                $signed({sum_s1[2*i+1][32], sum_s1[2*i+1]});
        end
    end

    // Stage 3: 4 -> 2
    always_ff @(posedge clk) begin
        v_s3 <= v_s2;
        for (i = 0; i < (LANES/8); i++) begin
            sum_s3[i] <=
                $signed({sum_s2[2*i][33],   sum_s2[2*i]}) +
                $signed({sum_s2[2*i+1][33], sum_s2[2*i+1]});
        end
    end

    // Stage 4: 2 -> 1 (final)
    always_ff @(posedge clk) begin
        sum_out <= $signed({sum_s3[0][34], sum_s3[0]}) +
                   $signed({sum_s3[1][34], sum_s3[1]});
        sum_valid <= v_s3;
    end

endmodule
