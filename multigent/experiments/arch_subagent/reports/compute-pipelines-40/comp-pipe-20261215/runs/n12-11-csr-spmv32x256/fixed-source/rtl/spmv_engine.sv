module spmv_engine #(
  parameter int unsigned P_ROW_COUNT     = 32,
  parameter int unsigned P_COL_COUNT     = 256,
  parameter int unsigned P_ROW_PTR_COUNT = 33,
  parameter int unsigned P_MAX_NNZ       = 512,
  parameter int unsigned P_LANES         = 4
) (
  input  logic               clk,
  input  logic               rst,
  input  logic               start_fire,
  input  logic [15:0]        start_job_tag,
  output logic [5:0]         row_ptr_read_addr0,
  input  logic [9:0]         row_ptr_read_data0,
  output logic [8:0]         nz_read_addr0,
  output logic [8:0]         nz_read_addr1,
  output logic [8:0]         nz_read_addr2,
  output logic [8:0]         nz_read_addr3,
  input  logic signed [15:0] nz_val0,
  input  logic signed [15:0] nz_val1,
  input  logic signed [15:0] nz_val2,
  input  logic signed [15:0] nz_val3,
  input  logic [7:0]         nz_col0,
  input  logic [7:0]         nz_col1,
  input  logic [7:0]         nz_col2,
  input  logic [7:0]         nz_col3,
  output logic [7:0]         x_read_addr0,
  output logic [7:0]         x_read_addr1,
  output logic [7:0]         x_read_addr2,
  output logic [7:0]         x_read_addr3,
  input  logic signed [15:0] x_val0,
  input  logic signed [15:0] x_val1,
  input  logic signed [15:0] x_val2,
  input  logic signed [15:0] x_val3,
  output logic               busy,
  output logic               out_valid,
  input  logic               out_ready,
  output logic [4:0]         out_row,
  output logic signed [47:0] out_value,
  output logic [15:0]        out_job_tag
);

  // The archived public build has four signed INT16 lanes and one job at a time.
  localparam int ROW_W = (P_ROW_COUNT <= 1) ? 1 : $clog2(P_ROW_COUNT);
  localparam int PTR_W = $clog2(P_MAX_NNZ + 1);
  localparam int META_W = ROW_W + 2;
  localparam logic [ROW_W-1:0] LAST_ROW = ROW_W'(P_ROW_COUNT-1);

  typedef enum logic [2:0] {S_IDLE, S_SETUP, S_ISSUE, S_DRAIN, S_EMIT} state_t;
  state_t state_r;
  logic [ROW_W-1:0] issue_row, emit_row;
  logic [PTR_W-1:0] issue_ptr, row_end, remaining;
  logic [15:0] active_tag;
  logic issue_first, issue_last, issue_valid;
  logic [3:0] lane_valid;
  logic [35:0] issue_addresses;
  logic signed [47:0] result_rows [P_ROW_COUNT];

  logic batch_valid, batch_first, batch_last;
  logic [ROW_W-1:0] batch_row;
  logic signed [47:0] batch_sum, accumulator, accumulated;
  logic commit_valid;
  logic [ROW_W-1:0] commit_row;
  logic signed [47:0] commit_value;

  assign busy = state_r != S_IDLE && !rst;
  assign out_valid = state_r == S_EMIT && !rst;
  assign out_row = 5'(emit_row);
  assign out_value = result_rows[emit_row];
  assign out_job_tag = active_tag;

  assign row_ptr_read_addr0 = 6'(issue_row) + 6'd1;
  assign issue_valid = state_r == S_ISSUE && !rst;
  assign remaining = row_end - issue_ptr;
  assign issue_last = remaining <= PTR_W'(4);
  for (genvar lane = 0; lane < 4; lane++) begin : g_issue_lane
      // Empty rows send one all-masked batch, so they retain a real result slot.
      assign lane_valid[lane] = remaining > PTR_W'(lane);
      assign issue_addresses[lane*9 +: 9] = lane_valid[lane] ? 9'(issue_ptr + PTR_W'(lane)) : '0;
  end
  cp_csr_gather_sum #(.META_W(META_W)) u_gather (
    .clk(clk), .rst(rst), .in_valid(issue_valid), .in_lane_valid(lane_valid),
    .in_nz_addr(issue_addresses), .in_meta({issue_row, issue_first, issue_last}),
    .nz_addr({nz_read_addr3, nz_read_addr2, nz_read_addr1, nz_read_addr0}),
    .nz_col({nz_col3, nz_col2, nz_col1, nz_col0}), .nz_value({nz_val3, nz_val2, nz_val1, nz_val0}),
    .x_addr({x_read_addr3, x_read_addr2, x_read_addr1, x_read_addr0}),
    .x_value({x_val3, x_val2, x_val1, x_val0}), .out_valid(batch_valid),
    .out_meta({batch_row, batch_first, batch_last}), .out_sum(batch_sum)
  );

  // One reserved result slot per row. The accumulation pipe never waits for
  // the external sink, which can only see completed rows during S_EMIT.
  assign accumulated = (batch_first ? 48'sd0 : accumulator) + batch_sum;
  always_ff @(posedge clk) begin
    if (rst)
      commit_valid <= 1'b0;
    else
      commit_valid <= batch_valid && batch_last;

    if (batch_valid) begin
      accumulator <= accumulated;
      commit_value <= accumulated;
      commit_row <= batch_row;
    end
    if (commit_valid)
      result_rows[commit_row] <= commit_value;
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      state_r <= S_IDLE;
      issue_row <= '0;
      issue_ptr <= '0;
      emit_row <= '0;
    end else begin
      case (state_r)
        S_IDLE: if (start_fire) begin
          state_r <= S_SETUP;
          issue_row <= '0;
          issue_ptr <= '0; // Public CSR contract fixes row_ptr[0] to zero.
          active_tag <= start_job_tag;
        end
        S_SETUP: begin
          row_end <= PTR_W'(row_ptr_read_data0);
          issue_first <= 1'b1;
          state_r <= S_ISSUE;
        end
        S_ISSUE: begin
          issue_first <= 1'b0;
          if (issue_last) begin
            issue_ptr <= row_end;
            if (issue_row == LAST_ROW) begin
              state_r <= S_DRAIN;
            end else begin
              issue_row <= issue_row + 1'b1;
              state_r <= S_SETUP;
            end
          end else begin
            issue_ptr <= issue_ptr + PTR_W'(4);
          end
        end
        S_DRAIN: if (commit_valid && commit_row == LAST_ROW) begin
          emit_row <= '0;
          state_r <= S_EMIT;
        end
        S_EMIT: if (out_ready) begin
          if (emit_row == LAST_ROW)
            state_r <= S_IDLE;
          else
            emit_row <= emit_row + 1'b1;
        end
        default: state_r <= S_IDLE;
      endcase
    end
  end
endmodule
