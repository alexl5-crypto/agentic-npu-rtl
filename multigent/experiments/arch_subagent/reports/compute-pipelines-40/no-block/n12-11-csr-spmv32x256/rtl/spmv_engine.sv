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

  localparam int unsigned ROW_IDX_W = (P_ROW_COUNT <= 1) ? 1 : $clog2(P_ROW_COUNT);
  localparam int unsigned PTR_W     = (P_MAX_NNZ + 1 <= 1) ? 1 : $clog2(P_MAX_NNZ + 1);

  typedef enum logic [1:0] {
    S_IDLE  = 2'd0,
    S_SETUP = 2'd1,
    S_ACCUM = 2'd2,
    S_EMIT  = 2'd3
  } state_t;

  state_t state_r;
  logic setup_need_start_r;

  logic busy_r;
  logic [ROW_IDX_W-1:0] row_idx_r;
  logic [PTR_W-1:0] row_start_ptr_r;
  logic [PTR_W-1:0] row_end_ptr_r;
  logic [PTR_W-1:0] nz_k_ptr_r;
  logic signed [47:0] row_accum_r;
  logic row_finalize_pending_r;
  logic [ROW_IDX_W-1:0] emit_row_idx_r;
  logic [15:0] active_job_tag_r;

  logic signed [47:0] result_row_buffer [0:P_ROW_COUNT-1];

  logic has_work;
  logic [PTR_W-1:0] remaining;
  logic [2:0] batch_len;
  logic lane_en0, lane_en1, lane_en2, lane_en3;

  logic [PTR_W-1:0] nz_addr1_full;
  logic [PTR_W-1:0] nz_addr2_full;
  logic [PTR_W-1:0] nz_addr3_full;

  logic signed [31:0] prod0, prod1, prod2, prod3;
  logic signed [47:0] batch_sum;
  logic signed [47:0] accum_next;
  logic [PTR_W-1:0] k_inc;
  logic [PTR_W-1:0] k_next;

  logic out_fire;

  assign busy      = busy_r && !rst;
  assign out_valid = (state_r == S_EMIT) && !rst;
  assign out_row   = emit_row_idx_r;
  assign out_value = result_row_buffer[emit_row_idx_r];
  assign out_job_tag = active_job_tag_r;

  assign out_fire = out_valid && out_ready && !rst;

  always_comb begin
    row_ptr_read_addr0 = 6'd0;
    if (state_r == S_SETUP) begin
      if (setup_need_start_r)
        row_ptr_read_addr0 = {1'b0, row_idx_r};
      else
        row_ptr_read_addr0 = {1'b0, row_idx_r} + 6'd1;
    end
  end

  always_comb begin
    has_work  = (nz_k_ptr_r < row_end_ptr_r);
    remaining = row_end_ptr_r - nz_k_ptr_r;

    if (!has_work)
      batch_len = 3'd0;
    else if (remaining >= 10'd4)
      batch_len = 3'd4;
    else
      batch_len = remaining[2:0];

    lane_en0 = has_work && (remaining > 10'd0);
    lane_en1 = has_work && (remaining > 10'd1);
    lane_en2 = has_work && (remaining > 10'd2);
    lane_en3 = has_work && (remaining > 10'd3);

    nz_addr1_full = nz_k_ptr_r + {{(PTR_W-1){1'b0}}, 1'b1};
    nz_addr2_full = nz_k_ptr_r + {{(PTR_W-1){1'b0}}, 1'b1} + {{(PTR_W-1){1'b0}}, 1'b1};
    nz_addr3_full = nz_k_ptr_r + {{(PTR_W-1){1'b0}}, 1'b1} + {{(PTR_W-1){1'b0}}, 1'b1} + {{(PTR_W-1){1'b0}}, 1'b1};

    nz_read_addr0 = lane_en0 ? nz_k_ptr_r[8:0]    : 9'd0;
    nz_read_addr1 = lane_en1 ? nz_addr1_full[8:0] : 9'd0;
    nz_read_addr2 = lane_en2 ? nz_addr2_full[8:0] : 9'd0;
    nz_read_addr3 = lane_en3 ? nz_addr3_full[8:0] : 9'd0;
  end

  always_comb begin
    prod0 = $signed(nz_val0) * $signed(x_val0);
    prod1 = $signed(nz_val1) * $signed(x_val1);
    prod2 = $signed(nz_val2) * $signed(x_val2);
    prod3 = $signed(nz_val3) * $signed(x_val3);

    batch_sum = 48'sd0;
    if (lane_en0) batch_sum = batch_sum + {{16{prod0[31]}}, prod0};
    if (lane_en1) batch_sum = batch_sum + {{16{prod1[31]}}, prod1};
    if (lane_en2) batch_sum = batch_sum + {{16{prod2[31]}}, prod2};
    if (lane_en3) batch_sum = batch_sum + {{16{prod3[31]}}, prod3};

    k_inc = has_work ? {{(PTR_W-3){1'b0}}, batch_len} : '0;
    k_next = nz_k_ptr_r + k_inc;
    accum_next = row_accum_r + (has_work ? batch_sum : 48'sd0);
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      state_r                <= S_IDLE;
      setup_need_start_r     <= 1'b0;
      busy_r                 <= 1'b0;
      row_idx_r              <= '0;
      row_start_ptr_r        <= '0;
      row_end_ptr_r          <= '0;
      nz_k_ptr_r             <= '0;
      row_accum_r            <= '0;
      row_finalize_pending_r <= 1'b0;
      emit_row_idx_r         <= '0;
      active_job_tag_r       <= 16'd0;
    end else begin
      unique case (state_r)
        S_IDLE: begin
          if (start_fire) begin
            state_r                <= S_SETUP;
            setup_need_start_r     <= 1'b1;
            busy_r                 <= 1'b1;
            row_idx_r              <= '0;
            row_start_ptr_r        <= '0;
            row_end_ptr_r          <= '0;
            nz_k_ptr_r             <= '0;
            row_accum_r            <= '0;
            row_finalize_pending_r <= 1'b0;
            emit_row_idx_r         <= '0;
            active_job_tag_r       <= start_job_tag;
          end
        end

        S_SETUP: begin
          row_finalize_pending_r <= 1'b0;
          if (setup_need_start_r) begin
            row_start_ptr_r    <= row_ptr_read_data0;
            nz_k_ptr_r         <= row_ptr_read_data0;
            row_accum_r        <= 48'sd0;
            setup_need_start_r <= 1'b0;
          end else begin
            row_end_ptr_r <= row_ptr_read_data0;
            state_r       <= S_ACCUM;
          end
        end

        S_ACCUM: begin
          if (row_finalize_pending_r) begin
            result_row_buffer[row_idx_r] <= row_accum_r;
            row_finalize_pending_r <= 1'b0;

            if (row_idx_r == P_ROW_COUNT-1) begin
              state_r        <= S_EMIT;
              emit_row_idx_r <= '0;
              row_accum_r    <= '0;
            end else begin
              row_idx_r          <= row_idx_r + {{(ROW_IDX_W-1){1'b0}},1'b1};
              row_start_ptr_r    <= row_end_ptr_r;
              nz_k_ptr_r         <= row_end_ptr_r;
              row_accum_r        <= 48'sd0;
              setup_need_start_r <= 1'b0;
              state_r            <= S_SETUP;
            end
          end else if (!has_work) begin
            result_row_buffer[row_idx_r] <= row_accum_r;

            if (row_idx_r == P_ROW_COUNT-1) begin
              state_r        <= S_EMIT;
              emit_row_idx_r <= '0;
              row_accum_r    <= '0;
            end else begin
              row_idx_r          <= row_idx_r + {{(ROW_IDX_W-1){1'b0}},1'b1};
              row_start_ptr_r    <= row_end_ptr_r;
              nz_k_ptr_r         <= row_end_ptr_r;
              row_accum_r        <= 48'sd0;
              setup_need_start_r <= 1'b0;
              state_r            <= S_SETUP;
            end
          end else begin
            nz_k_ptr_r  <= k_next;
            row_accum_r <= accum_next;
            if (k_next >= row_end_ptr_r)
              row_finalize_pending_r <= 1'b1;
          end
        end

        S_EMIT: begin
          if (out_fire) begin
            if (emit_row_idx_r == P_ROW_COUNT-1) begin
              state_r          <= S_IDLE;
              busy_r           <= 1'b0;
              emit_row_idx_r   <= '0;
              active_job_tag_r <= 16'd0;
            end else begin
              emit_row_idx_r <= emit_row_idx_r + {{(ROW_IDX_W-1){1'b0}},1'b1};
            end
          end
        end

        default: begin
          state_r <= S_IDLE;
        end
      endcase
    end
  end

endmodule
