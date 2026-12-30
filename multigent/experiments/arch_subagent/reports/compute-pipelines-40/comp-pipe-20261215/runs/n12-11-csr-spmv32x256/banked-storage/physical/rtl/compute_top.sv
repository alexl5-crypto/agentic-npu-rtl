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

  // Row-pointer access belongs to the original scheduler. Operand stores use
  // 1D memories with one locally decoded write port.
  logic [9:0] row_ptr_rf [0:ROW_PTR_COUNT-1];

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

  // Each vector copy has one independent read port, so equal column
  // lookups across lanes never conflict. A host write updates all copies.
  for (genvar lane = 0; lane < LANES; lane++) begin : g_vector_bank
    logic signed [DATA_W-1:0] words [0:COLS-1];
    always_ff @(posedge clk)
      if (load_fire && load_kind == 2'b00)
        words[load_addr[COL_W-1:0]] <= $signed(load_data[15:0]);
    assign cp_x_value[lane*DATA_W +: DATA_W] = words[cp_x_addr[lane*COL_W +: COL_W]];
  end

  // Address low bits select an interleaved nonzero bank. Preserve the exact
  // per-lane combinational lookup at the gather input, including partial groups.
  logic [23:0] nz_bank0 [0:NZ_BANK_DEPTH-1];
  logic [23:0] nz_bank1 [0:NZ_BANK_DEPTH-1];
  logic [23:0] nz_bank2 [0:NZ_BANK_DEPTH-1];
  logic [23:0] nz_bank3 [0:NZ_BANK_DEPTH-1];
  wire [1:0] write_bank = load_addr[1:0];
  wire [NZ_ADDR_W-3:0] write_index = load_addr[NZ_ADDR_W-1:2];
  wire [23:0] write_record = load_data[23:0];

  always_ff @(posedge clk) begin
    if (load_fire && load_kind == 2'b10) begin
      case (write_bank)
        2'd0: nz_bank0[write_index] <= write_record;
        2'd1: nz_bank1[write_index] <= write_record;
        2'd2: nz_bank2[write_index] <= write_record;
        2'd3: nz_bank3[write_index] <= write_record;
      endcase
    end
  end

  function automatic logic [23:0] read_nz(input logic [NZ_ADDR_W-1:0] address);
    logic [NZ_ADDR_W-3:0] word_index;
    word_index = address[NZ_ADDR_W-1:2];
    case (address[1:0])
      2'd0: read_nz = nz_bank0[word_index];
      2'd1: read_nz = nz_bank1[word_index];
      2'd2: read_nz = nz_bank2[word_index];
      2'd3: read_nz = nz_bank3[word_index];
      default: read_nz = 'x;
    endcase
  endfunction

  for (genvar lane = 0; lane < LANES; lane++) begin : g_nz_lane
    logic [23:0] record;
    assign record = read_nz(cp_nz_addr[lane*NZ_ADDR_W +: NZ_ADDR_W]);
    assign cp_nz_col[lane*COL_W +: COL_W] = record[23:16];
    assign cp_nz_value[lane*DATA_W +: DATA_W] = record[15:0];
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
  integer r;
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
      // Operand writes occur in their local memory processes.
      if (load_fire && load_kind == 2'b01)
        row_ptr_rf[load_addr] <= load_data[9:0];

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
              out_row      <= 5'(emit_row_ctr + 6'd1);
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
