module compute_top #(
  parameter int ROWS          = 32,
  parameter int COLS          = 256,
  parameter int NZ_CAPACITY   = 512,
  parameter int ROW_PTR_COUNT = 33,
  parameter int LANES         = 4,
  parameter int ACC_W         = 48
) (
  input  logic              clk,
  input  logic              rst,
  input  logic              load_valid,
  output logic              load_ready,
  input  logic [1:0]        load_kind,
  input  logic [8:0]        load_addr,
  input  logic [31:0]       load_data,
  input  logic              start_valid,
  output logic              start_ready,
  input  logic [15:0]       job_tag,
  output logic              busy,
  output logic              out_valid,
  input  logic              out_ready,
  output logic [4:0]        out_row,
  output logic signed [47:0] out_value,
  output logic [15:0]       out_job_tag
);

  localparam int DATA_W    = 16;
  localparam int COL_W     = 8;
  localparam int NZ_ADDR_W = 9;
  localparam int META_W    = 7; // {row_idx[4:0], first, last}
  localparam int BANKS     = 4;
  localparam int NZ_BANK_DEPTH = NZ_CAPACITY / BANKS;

  localparam int STATE_IDLE    = 2'd0;
  localparam int STATE_COMPUTE = 2'd1;
  localparam int STATE_EMIT    = 2'd2;

  logic [1:0] state;

  // Resident storages
  logic signed [DATA_W-1:0] x_rf [0:LANES-1][0:COLS-1];
  logic [9:0] row_ptr_rf [0:ROW_PTR_COUNT-1];
  logic [23:0] nz_bank [0:BANKS-1][0:NZ_BANK_DEPTH-1]; // {col[23:16], value[15:0]}

  // Per-job row result buffer
  logic signed [ACC_W-1:0] row_results_buffer [0:ROWS-1];

  // Job/control state
  logic [15:0] active_job_tag;
  logic [5:0]  row_ctr;          // 0..ROWS sentinel at ROWS
  logic [9:0]  row_start_ptr;
  logic [9:0]  row_end_ptr;
  logic [9:0]  nz_issue_ptr;
  logic [8:0]  issued_groups;
  logic [8:0]  retired_groups;
  logic [5:0]  emit_row_ctr;

  // Load legality
  logic load_legal;
  always_comb begin
    load_legal = 1'b0;
    unique case (load_kind)
      2'b00: load_legal = (load_addr < COLS);
      2'b01: load_legal = (load_addr < ROW_PTR_COUNT);
      2'b10: load_legal = (load_addr < NZ_CAPACITY);
      default: load_legal = 1'b0;
    endcase
  end

  // Ready signals (respect reset and load priority)
  always_comb begin
    load_ready  = (!rst) && (state == STATE_IDLE) && load_legal;
    start_ready = (!rst) && (state == STATE_IDLE) && !(load_valid && load_ready);
  end

  logic load_fire, start_fire, out_fire;
  always_comb begin
    load_fire  = load_valid  && load_ready  && !rst;
    start_fire = start_valid && start_ready && !rst;
    out_fire   = out_valid   && out_ready   && !rst;
  end

  assign busy = (state != STATE_IDLE);

  // cp_csr_gather_sum interface
  logic                      cp_in_valid;
  logic [LANES-1:0]          cp_in_lane_valid;
  logic [LANES*NZ_ADDR_W-1:0] cp_in_nz_addr;
  logic [META_W-1:0]         cp_in_meta;

  logic [LANES*NZ_ADDR_W-1:0] cp_nz_addr;
  logic [LANES*COL_W-1:0]    cp_nz_col;
  logic [LANES*DATA_W-1:0]   cp_nz_value;
  logic [LANES*COL_W-1:0]    cp_x_addr;
  logic [LANES*DATA_W-1:0]   cp_x_value;

  logic                      cp_out_valid;
  logic [META_W-1:0]         cp_out_meta;
  logic signed [ACC_W-1:0]   cp_out_sum;

  // Issue combinational
  integer li;
  logic [9:0] rem_nnz;
  always_comb begin
    cp_in_valid      = 1'b0;
    cp_in_lane_valid = '0;
    cp_in_nz_addr    = '0;
    cp_in_meta       = '0;

    if ((state == STATE_COMPUTE) && (row_ctr < ROWS) && (nz_issue_ptr < row_end_ptr)) begin
      rem_nnz = row_end_ptr - nz_issue_ptr;
      cp_in_valid = 1'b1;
      for (li = 0; li < LANES; li = li + 1) begin
        cp_in_lane_valid[li] = (li < rem_nnz);
        cp_in_nz_addr[li*NZ_ADDR_W +: NZ_ADDR_W] = nz_issue_ptr + li;
      end
      cp_in_meta = {row_ctr[4:0], (nz_issue_ptr == row_start_ptr), ((nz_issue_ptr + LANES) >= row_end_ptr)};
    end
  end

  // Gather memory reads (combinational)
  integer gl;
  logic [NZ_ADDR_W-1:0] lane_nz_addr;
  logic [1:0] lane_bank;
  logic [NZ_ADDR_W-3:0] lane_idx;
  logic [COL_W-1:0] lane_x_addr;
  always_comb begin
    cp_nz_col   = '0;
    cp_nz_value = '0;
    cp_x_value  = '0;

    for (gl = 0; gl < LANES; gl = gl + 1) begin
      lane_nz_addr = cp_nz_addr[gl*NZ_ADDR_W +: NZ_ADDR_W];
      lane_bank    = lane_nz_addr[1:0];
      lane_idx     = lane_nz_addr[NZ_ADDR_W-1:2];

      cp_nz_col[gl*COL_W +: COL_W]     = nz_bank[lane_bank][lane_idx][23:16];
      cp_nz_value[gl*DATA_W +: DATA_W] = nz_bank[lane_bank][lane_idx][15:0];

      lane_x_addr = cp_x_addr[gl*COL_W +: COL_W];
      cp_x_value[gl*DATA_W +: DATA_W] = x_rf[gl][lane_x_addr];
    end
  end

  cp_csr_gather_sum #(
    .LANES(LANES),
    .NZ_ADDR_W(NZ_ADDR_W),
    .COL_W(COL_W),
    .DATA_W(DATA_W),
    .ACC_W(ACC_W),
    .META_W(META_W)
  ) u_cp_csr_gather_sum (
    .clk(clk),
    .rst(rst),
    .in_valid(cp_in_valid),
    .in_lane_valid(cp_in_lane_valid),
    .in_nz_addr(cp_in_nz_addr),
    .in_meta(cp_in_meta),
    .nz_addr(cp_nz_addr),
    .nz_col(cp_nz_col),
    .nz_value(cp_nz_value),
    .x_addr(cp_x_addr),
    .x_value(cp_x_value),
    .out_valid(cp_out_valid),
    .out_meta(cp_out_meta),
    .out_sum(cp_out_sum)
  );

  // Sequential control/datapath
  integer r, wl;
  logic [4:0] acc_row_idx;
  logic issue_row_done;
  always_ff @(posedge clk) begin
    if (rst) begin
      state          <= STATE_IDLE;
      active_job_tag <= 16'd0;
      row_ctr        <= 6'd0;
      row_start_ptr  <= 10'd0;
      row_end_ptr    <= 10'd0;
      nz_issue_ptr   <= 10'd0;
      issued_groups  <= 9'd0;
      retired_groups <= 9'd0;
      emit_row_ctr   <= 6'd0;
      out_valid      <= 1'b0;
      out_row        <= 5'd0;
      out_value      <= '0;
      out_job_tag    <= 16'd0;
    end else begin
      // Apply load if accepted (idle-only by ready)
      if (load_fire) begin
        unique case (load_kind)
          2'b00: begin
            for (wl = 0; wl < LANES; wl = wl + 1) begin
              x_rf[wl][load_addr[COL_W-1:0]] <= $signed(load_data[15:0]);
            end
          end
          2'b01: begin
            row_ptr_rf[load_addr] <= load_data[9:0];
          end
          2'b10: begin
            nz_bank[load_addr[1:0]][load_addr[8:2]] <= {load_data[23:16], load_data[15:0]};
          end
          default: begin end
        endcase
      end

      // Accumulate any returned group sum
      if (cp_out_valid) begin
        acc_row_idx = cp_out_meta[6:2];
        row_results_buffer[acc_row_idx] <= row_results_buffer[acc_row_idx] + cp_out_sum;
        retired_groups <= retired_groups + 9'd1;
      end

      unique case (state)
        STATE_IDLE: begin
          out_valid <= 1'b0;
          if (start_fire) begin
            active_job_tag <= job_tag;
            for (r = 0; r < ROWS; r = r + 1) begin
              row_results_buffer[r] <= '0;
            end
            row_ctr        <= 6'd0;
            row_start_ptr  <= row_ptr_rf[0];
            row_end_ptr    <= row_ptr_rf[1];
            nz_issue_ptr   <= row_ptr_rf[0];
            issued_groups  <= 9'd0;
            retired_groups <= 9'd0;
            emit_row_ctr   <= 6'd0;
            state          <= STATE_COMPUTE;
          end
        end

        STATE_COMPUTE: begin
          // Issue bookkeeping
          if (cp_in_valid) begin
            issued_groups <= issued_groups + 9'd1;
            issue_row_done = ((nz_issue_ptr + LANES) >= row_end_ptr);
            if (issue_row_done) begin
              if (row_ctr == (ROWS-1)) begin
                row_ctr <= ROWS;
              end else begin
                row_ctr       <= row_ctr + 6'd1;
                row_start_ptr <= row_end_ptr;
                row_end_ptr   <= row_ptr_rf[row_ctr + 6'd2];
                nz_issue_ptr  <= row_end_ptr;
              end
            end else begin
              nz_issue_ptr <= nz_issue_ptr + LANES;
            end
          end else begin
            // Empty-row fast progress (one row per cycle)
            if ((row_ctr < ROWS) && (nz_issue_ptr >= row_end_ptr)) begin
              if (row_ctr == (ROWS-1)) begin
                row_ctr <= ROWS;
              end else begin
                row_ctr       <= row_ctr + 6'd1;
                row_start_ptr <= row_end_ptr;
                row_end_ptr   <= row_ptr_rf[row_ctr + 6'd2];
                nz_issue_ptr  <= row_end_ptr;
              end
            end
          end

          // Transition when all rows scheduled and all issued groups retired
          if ((row_ctr == ROWS) && (retired_groups == issued_groups) && !cp_in_valid) begin
            state        <= STATE_EMIT;
            emit_row_ctr <= 6'd0;
            out_valid    <= 1'b1;
            out_row      <= 5'd0;
            out_value    <= row_results_buffer[0];
            out_job_tag  <= active_job_tag;
          end
        end

        STATE_EMIT: begin
          if (out_fire) begin
            if (emit_row_ctr == (ROWS-1)) begin
              out_valid <= 1'b0;
              state     <= STATE_IDLE;
            end else begin
              emit_row_ctr <= emit_row_ctr + 6'd1;
              out_row      <= (emit_row_ctr + 6'd1)[4:0];
              out_value    <= row_results_buffer[emit_row_ctr + 6'd1];
              out_job_tag  <= active_job_tag;
              out_valid    <= 1'b1;
            end
          end
        end

        default: begin
          state <= STATE_IDLE;
          out_valid <= 1'b0;
        end
      endcase
    end
  end

endmodule
