module bf_result_read_mux #(
  parameter int ROWS   = 64,
  parameter int ACC_W  = 48,
  parameter int COMB_W = 49
) (
  input  logic                    clk,
  input  logic                    rst,
  input  logic                    req_valid,
  output logic                    req_ready,
  input  logic [15:0]             req_payload,
  input  logic signed [ACC_W-1:0] eng0_row,
  input  logic signed [ACC_W-1:0] eng1_row,
  input  logic signed [ACC_W-1:0] eng2_row,
  input  logic signed [ACC_W-1:0] eng3_row,
  input  logic signed [COMB_W-1:0] real_row,
  input  logic signed [COMB_W-1:0] imag_row,
  output logic                    rsp_valid,
  input  logic                    rsp_ready,
  output logic [63:0]             rsp_payload,
  output logic                    decode_error
);
  logic stg0_valid, stg1_valid;
  logic [2:0] stg0_source;
  logic [1:0] stg0_engine;
  logic [63:0] stg1_payload;

  logic [2:0] src;
  logic [1:0] eng;
  logic [5:0] row;
  logic [4:0] hi;
  logic req_illegal;

  assign src = req_payload[2:0];
  assign eng = req_payload[4:3];
  assign row = req_payload[10:5];
  assign hi  = req_payload[15:11];

  assign req_illegal = !(
      ((src == 3'b000) && (eng <= 2'b11) && (row < ROWS) && (hi == 5'b00000)) ||
      ((src == 3'b100) && (eng == 2'b00) && (row < ROWS) && (hi == 5'b00000)) ||
      ((src == 3'b101) && (eng == 2'b00) && (row < ROWS) && (hi == 5'b00000))
  );

  assign req_ready = !stg0_valid && !stg1_valid && !rsp_valid;

  always_ff @(posedge clk) begin
    logic signed [63:0] sel64;
    if (rst) begin
      stg0_valid    <= 1'b0;
      stg1_valid    <= 1'b0;
      stg0_source   <= 3'b000;
      stg0_engine   <= 2'b00;
      stg1_payload  <= 64'd0;
      rsp_valid     <= 1'b0;
      rsp_payload   <= 64'd0;
      decode_error  <= 1'b0;
    end else begin
      decode_error <= 1'b0;

      if (req_valid && req_ready) begin
        stg0_valid  <= 1'b1;
        stg0_source <= src;
        stg0_engine <= eng;
        if (req_illegal) decode_error <= 1'b1;
      end

      if (stg0_valid) begin
        sel64 = 64'sd0;
        case (stg0_source)
          3'b000: begin
            case (stg0_engine)
              2'b00: sel64 = $signed(eng0_row);
              2'b01: sel64 = $signed(eng1_row);
              2'b10: sel64 = $signed(eng2_row);
              2'b11: sel64 = $signed(eng3_row);
              default: sel64 = 64'sd0;
            endcase
          end
          3'b100: sel64 = $signed(real_row);
          3'b101: sel64 = $signed(imag_row);
          default: sel64 = 64'sd0;
        endcase
        stg1_payload <= sel64[63:0];
        stg1_valid   <= 1'b1;
        stg0_valid   <= 1'b0;
      end

      if (!rsp_valid && stg1_valid) begin
        rsp_payload <= stg1_payload;
        rsp_valid   <= 1'b1;
        stg1_valid  <= 1'b0;
      end

      if (rsp_valid && rsp_ready) begin
        rsp_valid <= 1'b0;
      end
    end
  end

endmodule
