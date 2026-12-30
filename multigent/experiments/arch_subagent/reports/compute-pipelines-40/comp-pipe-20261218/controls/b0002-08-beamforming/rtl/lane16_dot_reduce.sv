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

    (* use_dsp = "yes" *) logic signed [31:0] prod [0:LANES-1];
    logic signed [SUM_W-1:0] sum_comb;

    integer i;
    always_comb begin
        sum_comb = '0;
        for (i = 0; i < LANES; i++) begin
            prod[i] = $signed(a_vec[i*16 +: 16]) * $signed(b_vec[i*16 +: 16]);
            sum_comb = sum_comb + $signed({{(SUM_W-32){prod[i][31]}}, prod[i]});
        end
    end

    always_ff @(posedge clk) begin
        sum_out   <= sum_comb;
        sum_valid <= en;
    end

endmodule
