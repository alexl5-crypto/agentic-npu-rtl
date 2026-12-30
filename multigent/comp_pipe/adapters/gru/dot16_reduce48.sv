module dot16_reduce48 #(
  parameter int LANES  = 16,
  parameter int DATA_W = 16,
  parameter int PROD_W = 32,
  parameter int ACC_W  = 48
) (
  input  logic                         clk,
  input  logic                         en,
  input  logic [LANES*DATA_W-1:0]      a_vec,
  input  logic [LANES*DATA_W-1:0]      b_vec,
  output logic signed [ACC_W-1:0]      sum_out,
  output logic                         sum_valid
);

  logic signed [DATA_W-1:0] a_lane [0:LANES-1];
  logic signed [DATA_W-1:0] b_lane [0:LANES-1];

  logic signed [PROD_W-1:0] p0 [0:LANES-1];
  (* use_dsp = "no" *) logic signed [ACC_W-1:0] s1 [0:7];
  (* use_dsp = "no" *) logic signed [ACC_W-1:0] s2 [0:3];
  (* use_dsp = "no" *) logic signed [ACC_W-1:0] s3 [0:1];
  (* use_dsp = "no" *) logic signed [ACC_W-1:0] s4;

  logic [4:0] vpipe;

  genvar i;
  generate
    for (i = 0; i < LANES; i++) begin : g_unpack
      assign a_lane[i] = a_vec[(i*DATA_W) +: DATA_W];
      assign b_lane[i] = b_vec[(i*DATA_W) +: DATA_W];
    end
  endgenerate

  integer k;
  always_ff @(posedge clk) begin
    vpipe[0] <= en;

    if (en) begin
      for (k = 0; k < LANES; k = k + 1)
        p0[k] <= a_lane[k] * b_lane[k];
    end

    vpipe[1] <= vpipe[0];
    if (vpipe[0]) begin
      s1[0] <= $signed({{(ACC_W-PROD_W){p0[0][PROD_W-1]}}, p0[0]}) + $signed({{(ACC_W-PROD_W){p0[1][PROD_W-1]}}, p0[1]});
      s1[1] <= $signed({{(ACC_W-PROD_W){p0[2][PROD_W-1]}}, p0[2]}) + $signed({{(ACC_W-PROD_W){p0[3][PROD_W-1]}}, p0[3]});
      s1[2] <= $signed({{(ACC_W-PROD_W){p0[4][PROD_W-1]}}, p0[4]}) + $signed({{(ACC_W-PROD_W){p0[5][PROD_W-1]}}, p0[5]});
      s1[3] <= $signed({{(ACC_W-PROD_W){p0[6][PROD_W-1]}}, p0[6]}) + $signed({{(ACC_W-PROD_W){p0[7][PROD_W-1]}}, p0[7]});
      s1[4] <= $signed({{(ACC_W-PROD_W){p0[8][PROD_W-1]}}, p0[8]}) + $signed({{(ACC_W-PROD_W){p0[9][PROD_W-1]}}, p0[9]});
      s1[5] <= $signed({{(ACC_W-PROD_W){p0[10][PROD_W-1]}}, p0[10]}) + $signed({{(ACC_W-PROD_W){p0[11][PROD_W-1]}}, p0[11]});
      s1[6] <= $signed({{(ACC_W-PROD_W){p0[12][PROD_W-1]}}, p0[12]}) + $signed({{(ACC_W-PROD_W){p0[13][PROD_W-1]}}, p0[13]});
      s1[7] <= $signed({{(ACC_W-PROD_W){p0[14][PROD_W-1]}}, p0[14]}) + $signed({{(ACC_W-PROD_W){p0[15][PROD_W-1]}}, p0[15]});
    end

    vpipe[2] <= vpipe[1];
    if (vpipe[1]) begin
      s2[0] <= s1[0] + s1[1];
      s2[1] <= s1[2] + s1[3];
      s2[2] <= s1[4] + s1[5];
      s2[3] <= s1[6] + s1[7];
    end

    vpipe[3] <= vpipe[2];
    if (vpipe[2]) begin
      s3[0] <= s2[0] + s2[1];
      s3[1] <= s2[2] + s2[3];
    end

    vpipe[4] <= vpipe[3];
    if (vpipe[3])
      s4 <= s3[0] + s3[1];

    sum_out   <= s4;
    sum_valid <= vpipe[4];
  end

endmodule
