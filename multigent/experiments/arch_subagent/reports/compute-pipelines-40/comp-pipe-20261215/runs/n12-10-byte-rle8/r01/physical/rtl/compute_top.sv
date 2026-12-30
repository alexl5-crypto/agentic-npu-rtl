module compute_top #(
  parameter int LANES            = 8,
  parameter int TAG_W            = 16,
  parameter int MAX_RUN_LENGTH   = 255,
  parameter int FIFO_DEPTH       = 32,
  parameter int MAX_PACKET_BYTES = 1024,
  parameter int MAX_INPUT_BEATS  = (MAX_PACKET_BYTES + LANES - 1) / LANES,
  parameter int MAX_OUTPUT_BEATS = (MAX_PACKET_BYTES + LANES - 1) / LANES
) (
  input  logic              clk,
  input  logic              rst,
  input  logic              in_valid,
  output logic              in_ready,
  input  logic [63:0]       in_data,
  input  logic [3:0]        in_count,
  input  logic              in_last,
  input  logic [15:0]       in_tag,
  output logic              out_valid,
  input  logic              out_ready,
  output logic [127:0]      out_pairs,
  output logic [3:0]        out_count,
  output logic              out_last,
  output logic [15:0]       out_tag
);

  localparam int COUNT_W = $clog2(LANES + 1);

  // Elaboration-time contract guards from frozen architecture.
  initial begin
    if (LANES != 8) begin
      $error("compute_top: LANES must be 8");
    end
    if (TAG_W != 16) begin
      $error("compute_top: TAG_W must be 16");
    end
    if (MAX_RUN_LENGTH != 255) begin
      $error("compute_top: MAX_RUN_LENGTH must be 255");
    end
    if (MAX_PACKET_BYTES < 1 || MAX_PACKET_BYTES > 1024) begin
      $error("compute_top: MAX_PACKET_BYTES out of legal range [1,1024]");
    end
    if (MAX_INPUT_BEATS != ((MAX_PACKET_BYTES + LANES - 1) / LANES)) begin
      $error("compute_top: MAX_INPUT_BEATS legality violated");
    end
    if (MAX_OUTPUT_BEATS != ((MAX_PACKET_BYTES + LANES - 1) / LANES)) begin
      $error("compute_top: MAX_OUTPUT_BEATS legality violated");
    end
    if (FIFO_DEPTH < 4) begin
      $error("compute_top: FIFO_DEPTH must be >= 4");
    end
  end

  // Selected immutable catalog core.
  cp_byte_rle #(
    .LANES(LANES),
    .TAG_W(TAG_W),
    .MAX_RUN_LENGTH(MAX_RUN_LENGTH),
    .FIFO_DEPTH(FIFO_DEPTH)
  ) u_cp_byte_rle (
    .clk      (clk),
    .rst      (rst),
    .in_valid (in_valid),
    .in_ready (in_ready),
    .in_data  (in_data),
    .in_count (in_count[COUNT_W-1:0]),
    .in_last  (in_last),
    .in_tag   (in_tag),
    .out_valid(out_valid),
    .out_ready(out_ready),
    .out_pairs(out_pairs),
    .out_count(out_count[COUNT_W-1:0]),
    .out_last (out_last),
    .out_tag  (out_tag)
  );

endmodule
