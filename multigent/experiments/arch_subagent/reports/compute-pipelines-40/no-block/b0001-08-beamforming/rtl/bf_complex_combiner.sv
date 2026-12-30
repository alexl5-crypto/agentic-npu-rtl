module bf_complex_combiner #(
  parameter int ROWS   = 64,
  parameter int ACC_W  = 48,
  parameter int COMB_W = 49
) (
  input  logic                    clk,
  input  logic                    rst,
  input  logic                    start_combine,
  input  logic signed [ACC_W-1:0] s0_row,
  input  logic signed [ACC_W-1:0] s1_row,
  input  logic signed [ACC_W-1:0] s2_row,
  input  logic signed [ACC_W-1:0] s3_row,
  output logic [$clog2(ROWS)-1:0] src_row_index,
  output logic                    combine_busy,
  output logic                    combine_done,
  input  logic [$clog2(ROWS)-1:0] read_row_index,
  output logic signed [COMB_W-1:0] real_row,
  output logic signed [COMB_W-1:0] imag_row,
  output logic                    complex_valid
);
  logic signed [COMB_W-1:0] real_mem [0:ROWS-1];
  logic signed [COMB_W-1:0] imag_mem [0:ROWS-1];

  logic [$clog2(ROWS)-1:0] wr_idx;
  logic prime;

  wire signed [COMB_W-1:0] s0e = {{(COMB_W-ACC_W){s0_row[ACC_W-1]}}, s0_row};
  wire signed [COMB_W-1:0] s1e = {{(COMB_W-ACC_W){s1_row[ACC_W-1]}}, s1_row};
  wire signed [COMB_W-1:0] s2e = {{(COMB_W-ACC_W){s2_row[ACC_W-1]}}, s2_row};
  wire signed [COMB_W-1:0] s3e = {{(COMB_W-ACC_W){s3_row[ACC_W-1]}}, s3_row};

  always_ff @(posedge clk) begin
    if (rst) begin
      src_row_index <= '0;
      combine_busy  <= 1'b0;
      combine_done  <= 1'b0;
      complex_valid <= 1'b0;
      wr_idx        <= '0;
      prime         <= 1'b0;
      real_row      <= '0;
      imag_row      <= '0;
    end else begin
      real_row <= real_mem[read_row_index];
      imag_row <= imag_mem[read_row_index];

      if (start_combine && !combine_busy) begin
        src_row_index <= '0;
        combine_busy  <= 1'b1;
        combine_done  <= 1'b0;
        complex_valid <= 1'b0;
        wr_idx        <= '0;
        prime         <= 1'b0;
      end else if (combine_busy) begin
        if (!prime) begin
          prime <= 1'b1;
          if (ROWS > 1) src_row_index <= 1;
          else src_row_index <= '0;
        end else begin
          real_mem[wr_idx] <= s0e - s1e;
          imag_mem[wr_idx] <= s2e + s3e;

          if (wr_idx == ROWS-1) begin
            combine_busy  <= 1'b0;
            combine_done  <= 1'b1;
            complex_valid <= 1'b1;
            src_row_index <= '0;
            wr_idx        <= '0;
            prime         <= 1'b0;
          end else begin
            wr_idx <= wr_idx + 1'b1;
            src_row_index <= wr_idx + 1'b1;
          end
        end
      end
    end
  end

endmodule
