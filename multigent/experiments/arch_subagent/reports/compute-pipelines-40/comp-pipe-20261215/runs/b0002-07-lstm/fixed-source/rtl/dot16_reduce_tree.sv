module dot16_reduce_tree (
  input  logic clk,
  input  logic rst,
  input  logic in_valid,
  input  logic signed [16*32-1:0] lane_products,
  output logic out_valid,
  output logic signed [36:0] out_sum
);

  logic signed [31:0] p [0:15];

  logic signed [32:0] s1 [0:7];
  logic signed [33:0] s2 [0:3];
  logic signed [34:0] s3 [0:1];
  logic signed [35:0] s4;

  logic v1, v2, v3, v4;

  always_comb begin
    for (int i = 0; i < 16; i++) begin
      p[i] = lane_products[i*32 +: 32];
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      v1 <= 1'b0;
      v2 <= 1'b0;
      v3 <= 1'b0;
      v4 <= 1'b0;
    end else begin
      for (int i = 0; i < 8; i++) begin
        s1[i] <= $signed(p[2*i]) + $signed(p[2*i+1]);
      end

      for (int i = 0; i < 4; i++) begin
        s2[i] <= $signed(s1[2*i]) + $signed(s1[2*i+1]);
      end

      for (int i = 0; i < 2; i++) begin
        s3[i] <= $signed(s2[2*i]) + $signed(s2[2*i+1]);
      end

      s4 <= $signed(s3[0]) + $signed(s3[1]);

      v1 <= in_valid;
      v2 <= v1;
      v3 <= v2;
      v4 <= v3;

    end
  end

  // The old output copy was an extra register without arithmetic. Move its
  // slot to the grouped vector/weight feed while keeping the engine drain.
  assign out_valid = v4;
  assign out_sum = $signed({s4[35], s4});

endmodule
