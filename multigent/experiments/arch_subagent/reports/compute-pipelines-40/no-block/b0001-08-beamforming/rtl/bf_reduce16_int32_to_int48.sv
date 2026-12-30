module bf_reduce16_int32_to_int48 #(
  parameter int LANES = 16
) (
  input  logic                    clk,
  input  logic                    rst,
  input  logic                    in_valid,
  input  logic signed [16*32-1:0] in_products,
  output logic                    out_valid,
  output logic signed [47:0]      out_sum
);
  logic signed [32:0] s1_0, s1_1, s1_2, s1_3, s1_4, s1_5, s1_6, s1_7;
  logic signed [33:0] s2_0, s2_1, s2_2, s2_3;
  logic signed [34:0] s3_0, s3_1;
  logic signed [35:0] s4_0;
  logic v1, v2, v3, v4;

  wire signed [31:0] p0  = in_products[ 31:  0];
  wire signed [31:0] p1  = in_products[ 63: 32];
  wire signed [31:0] p2  = in_products[ 95: 64];
  wire signed [31:0] p3  = in_products[127: 96];
  wire signed [31:0] p4  = in_products[159:128];
  wire signed [31:0] p5  = in_products[191:160];
  wire signed [31:0] p6  = in_products[223:192];
  wire signed [31:0] p7  = in_products[255:224];
  wire signed [31:0] p8  = in_products[287:256];
  wire signed [31:0] p9  = in_products[319:288];
  wire signed [31:0] p10 = in_products[351:320];
  wire signed [31:0] p11 = in_products[383:352];
  wire signed [31:0] p12 = in_products[415:384];
  wire signed [31:0] p13 = in_products[447:416];
  wire signed [31:0] p14 = in_products[479:448];
  wire signed [31:0] p15 = in_products[511:480];

  always_ff @(posedge clk) begin
    if (rst) begin
      s1_0 <= '0; s1_1 <= '0; s1_2 <= '0; s1_3 <= '0;
      s1_4 <= '0; s1_5 <= '0; s1_6 <= '0; s1_7 <= '0;
      s2_0 <= '0; s2_1 <= '0; s2_2 <= '0; s2_3 <= '0;
      s3_0 <= '0; s3_1 <= '0;
      s4_0 <= '0;
      v1 <= 1'b0; v2 <= 1'b0; v3 <= 1'b0; v4 <= 1'b0;
      out_valid <= 1'b0;
      out_sum <= '0;
    end else begin
      s1_0 <= $signed(p0)  + $signed(p1);
      s1_1 <= $signed(p2)  + $signed(p3);
      s1_2 <= $signed(p4)  + $signed(p5);
      s1_3 <= $signed(p6)  + $signed(p7);
      s1_4 <= $signed(p8)  + $signed(p9);
      s1_5 <= $signed(p10) + $signed(p11);
      s1_6 <= $signed(p12) + $signed(p13);
      s1_7 <= $signed(p14) + $signed(p15);

      s2_0 <= $signed(s1_0) + $signed(s1_1);
      s2_1 <= $signed(s1_2) + $signed(s1_3);
      s2_2 <= $signed(s1_4) + $signed(s1_5);
      s2_3 <= $signed(s1_6) + $signed(s1_7);

      s3_0 <= $signed(s2_0) + $signed(s2_1);
      s3_1 <= $signed(s2_2) + $signed(s2_3);

      s4_0 <= $signed(s3_0) + $signed(s3_1);

      v1 <= in_valid;
      v2 <= v1;
      v3 <= v2;
      v4 <= v3;

      out_valid <= v4;
      out_sum   <= {{(48-36){s4_0[35]}}, s4_0};
    end
  end

endmodule
