module stereo_gemm_pe #(
  parameter int IN_W   = 16,
  parameter int PROD_W = 32,
  parameter int ACC_W  = 48
) (
  input  logic                      clk,
  input  logic                      rst,
  input  logic                      valid_in,
  input  logic                      acc_clear,
  input  logic signed [IN_W-1:0]    a_in,
  input  logic signed [IN_W-1:0]    b_in,
  output logic signed [IN_W-1:0]    a_out,
  output logic signed [IN_W-1:0]    b_out,
  output logic signed [ACC_W-1:0]   acc_value
);

  (* use_dsp = "yes" *) logic signed [PROD_W-1:0] prod_w;
  logic signed [ACC_W-1:0] prod_ext;
  logic signed [ACC_W-1:0] acc_reg;

  always_comb begin
    prod_w   = $signed(a_in) * $signed(b_in);
    prod_ext = {{(ACC_W-PROD_W){prod_w[PROD_W-1]}}, prod_w};
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      a_out <= '0;
      b_out <= '0;
    end else begin
      a_out <= a_in;
      b_out <= b_in;
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      acc_reg <= '0;
    end else if (valid_in) begin
      acc_reg <= (acc_clear ? '0 : acc_reg) + prod_ext;
    end
  end

  assign acc_value = acc_reg;

endmodule
