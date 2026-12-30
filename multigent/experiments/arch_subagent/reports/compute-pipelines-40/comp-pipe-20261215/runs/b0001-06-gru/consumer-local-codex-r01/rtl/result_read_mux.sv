module result_read_mux #(
  parameter int ENGINES   = 3,
  parameter int ROW_IDX_W = 7,
  parameter int ACC_W     = 48
) (
  input  logic                         clk,
  input  logic                         rst,
  input  logic                         req_valid,
  input  logic [1:0]                   req_engine,
  input  logic [ROW_IDX_W-1:0]         req_row,
  input  logic [ENGINES-1:0]           eng_done,
  input  logic [ENGINES-1:0]           eng_busy,
  input  logic [ENGINES*ACC_W-1:0]     eng_row_data_flat,
  output logic                         rsp_valid,
  input  logic                         rsp_ready,
  output logic [75:0]                  rsp_payload
);

  logic        v0, v1;
  logic [1:0]  e0, e1;
  logic [ROW_IDX_W-1:0] r0, r1;
  logic        d0, d1;
  logic        b0, b1;
  logic signed [ACC_W-1:0] data1;

  logic signed [ACC_W-1:0] sel_data_e0;
  logic [63:0] result64;
  logic addr_valid;

  always_comb begin
    case (e0)
      2'd0: sel_data_e0 = $signed(eng_row_data_flat[(0*ACC_W) +: ACC_W]);
      2'd1: sel_data_e0 = $signed(eng_row_data_flat[(1*ACC_W) +: ACC_W]);
      2'd2: sel_data_e0 = $signed(eng_row_data_flat[(2*ACC_W) +: ACC_W]);
      default: sel_data_e0 = '0;
    endcase
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      v0          <= 1'b0;
      v1          <= 1'b0;
      rsp_valid   <= 1'b0;
      rsp_payload <= '0;
    end else begin
      if (!rsp_valid || rsp_ready) begin
        rsp_valid <= v1;
        if (v1) begin
          result64   = {{(64-ACC_W){data1[ACC_W-1]}}, data1};
          addr_valid = d1 & ~b1;
          rsp_payload[75:74] <= e1;
          rsp_payload[73:67] <= r1;
          rsp_payload[66]    <= d1;
          rsp_payload[65]    <= b1;
          rsp_payload[64:1]  <= result64;
          rsp_payload[0]     <= addr_valid;
        end

        v1 <= v0;
        e1 <= e0;
        r1 <= r0;
        d1 <= d0;
        b1 <= b0;
        if (v0)
          data1 <= sel_data_e0;

        v0 <= req_valid;
        if (req_valid) begin
          e0 <= req_engine;
          r0 <= req_row;
          d0 <= eng_done[req_engine];
          b0 <= eng_busy[req_engine];
        end
      end
    end
  end

endmodule
