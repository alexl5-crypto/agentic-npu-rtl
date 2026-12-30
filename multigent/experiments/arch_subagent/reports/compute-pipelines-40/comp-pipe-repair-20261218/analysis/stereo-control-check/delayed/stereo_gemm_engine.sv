module stereo_gemm_engine #(
  parameter int GEMM_ROWS    = 40,
  parameter int GEMM_COLS    = 56,
  parameter int GEMM_K       = 64,
  parameter int IN_W         = 16,
  parameter int PROD_W       = 32,
  parameter int ACC_W        = 48,
  parameter int LOAD_DATA_W  = 512,
  parameter int PIPE_DRAIN   = 4,
  parameter int READ_RSP_LAT = 2
) (
  input  logic                               clk,
  input  logic                               rst,

  input  logic                               load_valid,
  output logic                               load_ready,
  input  logic                               load_operand,
  input  logic                               load_group,
  input  logic [$clog2(GEMM_K)-1:0]          load_k_addr,
  input  logic [LOAD_DATA_W-1:0]             load_data,

  input  logic                               start_pulse,
  input  logic                               sum_clear,

  output logic                               busy,
  output logic                               done,
  output logic                               error_set,

  input  logic                               resreq_valid,
  output logic                               resreq_ready,
  input  logic [$clog2(GEMM_ROWS*GEMM_COLS)-1:0] resreq_index,
  output logic                               resp_valid,
  input  logic                               resp_ready,
  output logic [63:0]                        resp_data
);

  localparam int LOAD_LANES = LOAD_DATA_W / IN_W;
  localparam int K_ADDR_W   = (GEMM_K <= 1) ? 1 : $clog2(GEMM_K);
  localparam int KCNT_W     = (GEMM_K <= 1) ? 1 : $clog2(GEMM_K + 1);
  localparam int IDX_W      = (GEMM_ROWS*GEMM_COLS <= 1) ? 1 : $clog2(GEMM_ROWS*GEMM_COLS);
  localparam int ROW_W      = (GEMM_ROWS <= 1) ? 1 : $clog2(GEMM_ROWS);
  localparam int COL_W      = (GEMM_COLS <= 1) ? 1 : $clog2(GEMM_COLS);
  localparam int MESH_TAIL  = (GEMM_ROWS - 1) + (GEMM_COLS - 1);
  localparam int DRAIN_CYC  = MESH_TAIL + PIPE_DRAIN + 1;
  localparam int DRAIN_W    = (DRAIN_CYC <= 1) ? 1 : $clog2(DRAIN_CYC + 1);

  localparam int TILE_R     = 8;
  localparam int TILE_C     = 8;
  localparam int TILE_ROWS  = (GEMM_ROWS + TILE_R - 1) / TILE_R;
  localparam int TILE_COLS  = (GEMM_COLS + TILE_C - 1) / TILE_C;
  localparam int NUM_TILES  = TILE_ROWS * TILE_COLS;

  typedef enum logic [1:0] {
    ST_IDLE  = 2'd0,
    ST_COMP  = 2'd1,
    ST_DRAIN = 2'd2,
    ST_DONE  = 2'd3
  } state_t;

  state_t state_q;

  logic [KCNT_W-1:0] k_issue_q;
  logic [DRAIN_W-1:0] drain_q;

  logic load_fire;
  logic start_legal;
  logic start_fire;
  logic issue_read;
  logic [K_ADDR_W-1:0] read_k_addr;
  logic load_k_legal;

  logic signed [IN_W-1:0] a_row_rd [0:GEMM_ROWS-1];
  logic signed [IN_W-1:0] b_col_rd [0:GEMM_COLS-1];

  logic signed [IN_W-1:0] a_skew [0:GEMM_ROWS-1][0:GEMM_ROWS-1];
  logic signed [IN_W-1:0] b_skew [0:GEMM_COLS-1][0:GEMM_COLS-1];

  logic signed [IN_W-1:0] a_bus [0:GEMM_ROWS-1][0:GEMM_COLS];
  logic signed [IN_W-1:0] b_bus [0:GEMM_ROWS][0:GEMM_COLS-1];

  logic signed [ACC_W-1:0] acc_mat [0:GEMM_ROWS-1][0:GEMM_COLS-1];

  logic pe_valid;
  logic clear_pending_q;
  logic [GEMM_ROWS-1:0] clear_row_q;

  logic legal_index;
  logic [ROW_W-1:0] req_row;
  logic [COL_W-1:0] req_col;

  logic tile_hit_comb [0:NUM_TILES-1];
  logic signed [ACC_W-1:0] tile_acc_comb [0:NUM_TILES-1];

  logic stage0_valid_q;
  logic stage0_hit_q [0:NUM_TILES-1];
  logic signed [ACC_W-1:0] stage0_acc_q [0:NUM_TILES-1];
  logic signed [ACC_W-1:0] selected_acc_stage0;

  logic [READ_RSP_LAT-1:0] rsp_pipe_valid;
  logic [63:0]             rsp_pipe_data [0:READ_RSP_LAT-1];
  logic rsp_pipe_adv;
  logic stage0_capture;
  logic stage0_to_rsp;

  assign busy = (state_q == ST_COMP) || (state_q == ST_DRAIN);
  assign done = (state_q == ST_DONE);

  assign load_ready = ~busy;
  assign load_fire  = load_valid && load_ready;
  assign start_legal = ~busy;
  assign start_fire  = start_pulse && start_legal;

  assign load_k_legal = ($unsigned(load_k_addr) < $unsigned(GEMM_K));

  assign issue_read = (state_q == ST_COMP) && (k_issue_q < KCNT_W'(GEMM_K));
  assign read_k_addr = k_issue_q[K_ADDR_W-1:0];

  assign pe_valid = busy;
  logic read_data_valid;
  always_ff @(posedge clk) read_data_valid <= !rst && issue_read;

  always_ff @(posedge clk) begin
    if (rst) begin
      clear_pending_q <= 1'b0;
    end else begin
      if (start_fire && sum_clear) begin
        clear_pending_q <= 1'b1;
      end else if (issue_read) begin
        clear_pending_q <= 1'b0;
      end
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      clear_row_q <= '0;
    end else begin
      for (int rr = 0; rr < GEMM_ROWS; rr++) begin
        clear_row_q[rr] <= clear_pending_q;
      end
    end
  end

  always_comb begin
    for (int rr = 0; rr < GEMM_ROWS; rr++) begin
      a_bus[rr][0] = a_skew[rr][rr];
    end
    for (int cc = 0; cc < GEMM_COLS; cc++) begin
      b_bus[0][cc] = b_skew[cc][cc];
    end
  end

  genvar gr;
  generate
    for (gr = 0; gr < GEMM_ROWS; gr++) begin : GEN_A_ROW_BANK
      localparam int ROW_IDX = gr;
      localparam int ROW_GROUP = ROW_IDX / LOAD_LANES;
      localparam int ROW_LANE = ROW_IDX % LOAD_LANES;
      localparam logic ROW_GROUP_BIT = ROW_GROUP[0];
      (* ram_style = "block" *) logic signed [IN_W-1:0] a_mem [0:GEMM_K-1];

      always_ff @(posedge clk) begin
        if (load_fire && (load_operand == 1'b0) && (load_group == ROW_GROUP_BIT) && load_k_legal) begin
          a_mem[load_k_addr] <= $signed(load_data[ROW_LANE*IN_W +: IN_W]);
        end
        if (issue_read) begin
          a_row_rd[ROW_IDX] <= a_mem[read_k_addr];
        end
      end
    end
  endgenerate

  genvar gc;
  generate
    for (gc = 0; gc < GEMM_COLS; gc++) begin : GEN_B_COL_BANK
      localparam int COL_IDX = gc;
      localparam int COL_GROUP = COL_IDX / LOAD_LANES;
      localparam int COL_LANE = COL_IDX % LOAD_LANES;
      localparam logic COL_GROUP_BIT = COL_GROUP[0];
      (* ram_style = "block" *) logic signed [IN_W-1:0] b_mem [0:GEMM_K-1];

      always_ff @(posedge clk) begin
        if (load_fire && (load_operand == 1'b1) && (load_group == COL_GROUP_BIT) && load_k_legal) begin
          b_mem[load_k_addr] <= $signed(load_data[COL_LANE*IN_W +: IN_W]);
        end
        if (issue_read) begin
          b_col_rd[COL_IDX] <= b_mem[read_k_addr];
        end
      end
    end
  endgenerate

  always_ff @(posedge clk) begin
    if (rst || start_fire) begin
      for (int rr = 0; rr < GEMM_ROWS; rr++) begin
        for (int dd = 0; dd < GEMM_ROWS; dd++) begin
          a_skew[rr][dd] <= '0;
        end
      end
      for (int cc = 0; cc < GEMM_COLS; cc++) begin
        for (int dd = 0; dd < GEMM_COLS; dd++) begin
          b_skew[cc][dd] <= '0;
        end
      end
    end else begin
      for (int rr = 0; rr < GEMM_ROWS; rr++) begin
        a_skew[rr][0] <= read_data_valid ? a_row_rd[rr] : '0;
        for (int dd = 1; dd < GEMM_ROWS; dd++) begin
          a_skew[rr][dd] <= a_skew[rr][dd-1];
        end
      end
      for (int cc = 0; cc < GEMM_COLS; cc++) begin
        b_skew[cc][0] <= read_data_valid ? b_col_rd[cc] : '0;
        for (int dd = 1; dd < GEMM_COLS; dd++) begin
          b_skew[cc][dd] <= b_skew[cc][dd-1];
        end
      end
    end
  end

  genvar rr, cc;
  generate
    for (rr = 0; rr < GEMM_ROWS; rr++) begin : GEN_PE_ROW
      for (cc = 0; cc < GEMM_COLS; cc++) begin : GEN_PE_COL
        stereo_gemm_pe #(
          .IN_W(IN_W),
          .PROD_W(PROD_W),
          .ACC_W(ACC_W)
        ) u_pe (
          .clk      (clk),
          .rst      (rst),
          .valid_in (pe_valid),
          .acc_clear(clear_row_q[rr]),
          .a_in     (a_bus[rr][cc]),
          .b_in     (b_bus[rr][cc]),
          .a_out    (a_bus[rr][cc+1]),
          .b_out    (b_bus[rr+1][cc]),
          .acc_value(acc_mat[rr][cc])
        );
      end
    end
  endgenerate

  always_ff @(posedge clk) begin
    if (rst) begin
      state_q    <= ST_IDLE;
      k_issue_q  <= '0;
      drain_q    <= '0;
      error_set  <= 1'b0;
    end else begin
      error_set <= 1'b0;

      if (start_pulse && ~start_legal) begin
        error_set <= 1'b1;
      end
      if (load_fire && ~load_k_legal) begin
        error_set <= 1'b1;
      end
      if (resreq_valid && done && ~busy && ~stage0_valid_q && ~legal_index) begin
        error_set <= 1'b1;
      end

      case (state_q)
        ST_IDLE: begin
          k_issue_q <= '0;
          drain_q <= '0;
          if (start_fire) begin
            state_q <= ST_COMP;
          end
        end

        ST_COMP: begin
          if (issue_read) begin
            k_issue_q <= k_issue_q + KCNT_W'(1);
            if (k_issue_q == KCNT_W'(GEMM_K-1)) begin
              state_q <= ST_DRAIN;
              drain_q <= '0;
            end
          end
        end

        ST_DRAIN: begin
          if (drain_q == DRAIN_W'(DRAIN_CYC-1)) begin
            state_q <= ST_DONE;
          end else begin
            drain_q <= drain_q + DRAIN_W'(1);
          end
        end

        ST_DONE: begin
          if (start_fire) begin
            state_q <= ST_COMP;
            k_issue_q <= '0;
            drain_q <= '0;
          end
        end

        default: begin
          state_q <= ST_IDLE;
          k_issue_q <= '0;
          drain_q <= '0;
        end
      endcase
    end
  end

  assign legal_index = (resreq_index < IDX_W'(GEMM_ROWS*GEMM_COLS));

  always_comb begin
    req_row = '0;
    req_col = '0;
    if (legal_index) begin
      req_row = ROW_W'($unsigned(resreq_index) / GEMM_COLS);
      req_col = COL_W'($unsigned(resreq_index) % GEMM_COLS);
    end
  end

  genvar tr, tc;
  generate
    for (tr = 0; tr < TILE_ROWS; tr++) begin : GEN_TILE_R
      for (tc = 0; tc < TILE_COLS; tc++) begin : GEN_TILE_C
        localparam int TIDX = tr*TILE_COLS + tc;
        localparam int TR_BASE = tr*TILE_R;
        localparam int TC_BASE = tc*TILE_C;

        always_comb begin
          tile_hit_comb[TIDX] = 1'b0;
          tile_acc_comb[TIDX] = '0;
          for (int lr = 0; lr < TILE_R; lr++) begin
            for (int lc = 0; lc < TILE_C; lc++) begin
              if (((TR_BASE + lr) < GEMM_ROWS) && ((TC_BASE + lc) < GEMM_COLS)) begin
                if ((req_row == ROW_W'(TR_BASE + lr)) && (req_col == COL_W'(TC_BASE + lc))) begin
                  tile_hit_comb[TIDX] = 1'b1;
                  tile_acc_comb[TIDX] = acc_mat[TR_BASE + lr][TC_BASE + lc];
                end
              end
            end
          end
        end
      end
    end
  endgenerate

  assign rsp_pipe_adv = ~(resp_valid && ~resp_ready);
  assign stage0_capture = resreq_valid && resreq_ready;
  assign stage0_to_rsp = stage0_valid_q && rsp_pipe_adv;

  assign resreq_ready = done && ~busy && ~stage0_valid_q && legal_index;

  always_ff @(posedge clk) begin
    if (rst) begin
      stage0_valid_q <= 1'b0;
      for (int t = 0; t < NUM_TILES; t++) begin
        stage0_hit_q[t] <= 1'b0;
        stage0_acc_q[t] <= '0;
      end
    end else begin
      if (stage0_capture) begin
        stage0_valid_q <= 1'b1;
        for (int t = 0; t < NUM_TILES; t++) begin
          stage0_hit_q[t] <= tile_hit_comb[t];
          stage0_acc_q[t] <= tile_acc_comb[t];
        end
      end else if (stage0_to_rsp) begin
        stage0_valid_q <= 1'b0;
      end
    end
  end

  always_comb begin
    selected_acc_stage0 = '0;
    for (int t = 0; t < NUM_TILES; t++) begin
      if (stage0_hit_q[t]) begin
        selected_acc_stage0 = stage0_acc_q[t];
      end
    end
  end

  assign resp_valid = rsp_pipe_valid[READ_RSP_LAT-1];
  assign resp_data  = rsp_pipe_data[READ_RSP_LAT-1];

  always_ff @(posedge clk) begin
    if (rst) begin
      rsp_pipe_valid <= '0;
      for (int p = 0; p < READ_RSP_LAT; p++) begin
        rsp_pipe_data[p] <= 64'd0;
      end
    end else if (rsp_pipe_adv) begin
      for (int p = READ_RSP_LAT-1; p > 0; p--) begin
        rsp_pipe_valid[p] <= rsp_pipe_valid[p-1];
        rsp_pipe_data[p]  <= rsp_pipe_data[p-1];
      end

      rsp_pipe_valid[0] <= stage0_valid_q;
      if (stage0_valid_q) begin
        rsp_pipe_data[0] <= {{(64-ACC_W){selected_acc_stage0[ACC_W-1]}}, selected_acc_stage0};
      end else begin
        rsp_pipe_data[0] <= 64'd0;
      end
    end
  end

endmodule
