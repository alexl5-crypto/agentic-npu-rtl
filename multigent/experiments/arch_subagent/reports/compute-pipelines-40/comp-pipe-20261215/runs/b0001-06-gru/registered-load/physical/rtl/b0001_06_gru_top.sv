module b0001_06_gru_top #(
  parameter int ENGINES      = 3,
  parameter int ROWS         = 96,
  parameter int LANES        = 16,
  parameter int K            = 512,
  parameter int KV_WORDS     = 32,
  parameter int DATA_W       = 16,
  parameter int ACC_W        = 48,
  parameter int LOAD_DATA_W  = 512,
  parameter int ROW_IDX_W    = 7,
  parameter int ENGINE_IDX_W = 2,
  parameter int KWORD_ADDR_W = 5
) (
  input  logic                     clk,
  input  logic                     rst,
  input  logic                     load_valid,
  output logic                     load_ready,
  input  logic [529:0]             load_payload,
  input  logic                     start_valid,
  output logic                     start_ready,
  input  logic [6:0]               start_payload,
  input  logic                     read_req_valid,
  output logic                     read_req_ready,
  input  logic [8:0]               read_req_payload,
  output logic                     read_rsp_valid,
  input  logic                     read_rsp_ready,
  output logic [75:0]              read_rsp_payload,
  output logic [ENGINES-1:0]       busy,
  output logic [ENGINES-1:0]       done,
  output logic                     protocol_error
);

  localparam int VEC_W = LANES * DATA_W;
  localparam int LOAD_DESTS = ENGINES + 1;
  localparam int LOAD_DEST_W = $clog2(LOAD_DESTS);
  localparam int LOAD_CMD_W = ROW_IDX_W + KWORD_ADDR_W + VEC_W;

  logic [1:0]                 ld_kind;
  logic [1:0]                 ld_engine;
  logic [1:0]                 ld_group;
  logic [ROW_IDX_W-1:0]       ld_row;
  logic [KWORD_ADDR_W-1:0]    ld_addr;
  logic [LOAD_DATA_W-1:0]     ld_data;

  assign ld_kind   = load_payload[529:528];
  assign ld_engine = load_payload[527:526];
  assign ld_group  = load_payload[525:524];
  assign ld_row    = load_payload[523:517];
  assign ld_addr   = load_payload[516:512];
  assign ld_data   = load_payload[511:0];

  logic [ENGINES-1:0] engine_busy;
  logic [ENGINES-1:0] engine_done;
  logic start_pending;
  logic [ENGINES-1:0] pending_mask;
  logic pending_sum_clear;

  // Reserve external engine ownership on the accepted start edge. The compute
  // launch one edge later follows the registered final operand write.
  assign busy = engine_busy | (start_pending ? pending_mask : '0);
  assign done = engine_done & ~(start_pending ? pending_mask : '0);

  logic any_busy;
  assign any_busy = |busy;

  logic ld_is_vector, ld_is_weight;
  logic load_legal;

  assign ld_is_vector = (ld_kind == 2'b00);
  assign ld_is_weight = (ld_kind == 2'b01);

  assign load_legal = (ld_group == 2'b00) &&
                      ((KWORD_ADDR_W+1)'({1'b0,ld_addr}) < (KWORD_ADDR_W+1)'(KV_WORDS)) &&
                      ((ld_is_vector && !any_busy) ||
                       (ld_is_weight && !any_busy && (ld_engine < ENGINES) && (ld_row < ROWS)));

  logic load_dispatch_ready;
  logic [LOAD_DEST_W-1:0] load_dest;
  logic [LOAD_DESTS-1:0] load_commit;
  logic [LOAD_DESTS*LOAD_CMD_W-1:0] load_out_cmd;

  assign load_dest = ld_is_vector ? LOAD_DEST_W'(ENGINES) : LOAD_DEST_W'(ld_engine);
  assign load_ready = load_legal && load_dispatch_ready;

  // Every destination consumes a queued command on its first valid edge.
  // Registered address, row and data travel with the selected write enable.
  cp_load_dispatch #(.CMD_W(LOAD_CMD_W), .DESTS(LOAD_DESTS)) u_load_dispatch (
    .clk(clk), .rst(rst), .in_valid(load_valid && load_legal),
    .in_ready(load_dispatch_ready), .in_dest(load_dest),
    .in_cmd({ld_row, ld_addr, ld_data[VEC_W-1:0]}),
    .out_valid(), .out_ready({LOAD_DESTS{1'b1}}),
    .out_cmd(load_out_cmd)
  );
  for (genvar target = 0; target < LOAD_DESTS; target++) begin : g_commit_load
    // The always-ready queue commits one edge after acceptance. Its generic
    // out_valid masks during reset. Commit the already accepted write even if
    // reset arrives on that edge, matching the persistent operand contract.
    always_ff @(posedge clk)
      load_commit[target] <= load_valid && load_ready && load_dest == LOAD_DEST_W'(target);
  end

  logic [2:0] start_mask;
  logic [2:0] start_bank_sel;
  logic       start_sum_clear;
  logic       start_legal;
  logic       start_fire;

  assign start_mask     = start_payload[2:0];
  assign start_bank_sel = start_payload[5:3];
  assign start_sum_clear= start_payload[6];

  assign start_legal = !any_busy && (start_bank_sel == 3'b000);
  assign start_ready = start_legal;
  assign start_fire  = start_valid && start_ready;

  always_ff @(posedge clk) begin
    if (rst) begin
      start_pending <= 1'b0;
    end else begin
      start_pending <= start_fire;
      if (start_fire) begin
        pending_mask      <= start_mask;
        pending_sum_clear <= start_sum_clear;
      end
    end
  end

  logic [1:0]              rr_engine;
  logic [ROW_IDX_W-1:0]    rr_row;
  logic                    read_req_legal;
  logic                    read_inflight;
  logic                    read_req_fire;

  assign rr_engine = read_req_payload[8:7];
  assign rr_row    = read_req_payload[6:0];

  assign read_req_legal = (rr_engine < ENGINES) && (rr_row < ROWS);
  assign read_req_ready = read_req_legal && !read_inflight;
  assign read_req_fire  = read_req_valid && read_req_ready;

  logic run_active;
  logic [ENGINES-1:0] active_mask;
  logic [KWORD_ADDR_W:0] global_issue_cnt;
  logic vec_re;
  logic [KWORD_ADDR_W-1:0] vec_raddr;
  logic vec_valid_d;
  logic [VEC_W-1:0] vec_rdata;

  logic selected_done;
  assign selected_done = ((engine_done & active_mask) == active_mask);

  always_ff @(posedge clk) begin
    if (rst) begin
      run_active       <= 1'b0;
      active_mask      <= '0;
      global_issue_cnt <= '0;
      vec_re           <= 1'b0;
      vec_raddr        <= '0;
      vec_valid_d      <= 1'b0;
    end else begin
      vec_valid_d <= vec_re;

      if (start_pending) begin
        active_mask      <= pending_mask;
        run_active       <= |pending_mask;
        global_issue_cnt <= '0;
        vec_re           <= 1'b0;
        vec_raddr        <= '0;
      end else if (run_active) begin
        if (global_issue_cnt < KV_WORDS) begin
          vec_re           <= 1'b1;
          vec_raddr        <= global_issue_cnt[KWORD_ADDR_W-1:0];
          global_issue_cnt <= global_issue_cnt + 1'b1;
        end else begin
          vec_re <= 1'b0;
        end

        if (selected_done) begin
          run_active <= 1'b0;
          vec_re     <= 1'b0;
        end
      end else begin
        vec_re <= 1'b0;
      end
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      read_inflight <= 1'b0;
    end else begin
      if (read_req_fire)
        read_inflight <= 1'b1;
      if (read_rsp_valid && read_rsp_ready)
        read_inflight <= 1'b0;
    end
  end

  logic protocol_error_set;
  always_comb begin
    protocol_error_set = 1'b0;
    if (load_valid && !load_legal)
      protocol_error_set = 1'b1;
    if (start_valid && !start_legal)
      protocol_error_set = 1'b1;
    if (read_req_valid && !read_req_legal)
      protocol_error_set = 1'b1;
  end

  always_ff @(posedge clk) begin
    if (rst)
      protocol_error <= 1'b0;
    else if (protocol_error_set)
      protocol_error <= 1'b1;
  end

  sync_word_bank #(
    .WIDTH(VEC_W),
    .DEPTH(KV_WORDS),
    .ADDR_W(KWORD_ADDR_W),
    .RAM_STYLE("block")
  ) u_vector_bank (
    .clk   (clk),
    .we    (load_commit[ENGINES]),
    .waddr (load_out_cmd[ENGINES*LOAD_CMD_W + VEC_W +: KWORD_ADDR_W]),
    .wdata (load_out_cmd[ENGINES*LOAD_CMD_W +: VEC_W]),
    .re    (vec_re),
    .raddr (vec_raddr),
    .rdata (vec_rdata)
  );

  logic [ENGINES-1:0]                     eng_start;
  logic [ENGINES-1:0][ACC_W-1:0]          eng_row_data;
  logic [ENGINES*ACC_W-1:0]               eng_row_data_flat;
  logic [ENGINES-1:0][KWORD_ADDR_W-1:0]   eng_vec_addr_unused;
  logic [ENGINES-1:0]                     eng_vec_re_unused;

  genvar ei;
  generate
    for (ei = 0; ei < ENGINES; ei++) begin : g_engine
      logic [LOAD_CMD_W-1:0] engine_load_cmd;
      assign engine_load_cmd = load_out_cmd[ei*LOAD_CMD_W +: LOAD_CMD_W];
      assign eng_start[ei] = start_pending && pending_mask[ei];

      gru_gemv_engine #(
        .ROWS(ROWS),
        .LANES(LANES),
        .K(K),
        .KV_WORDS(KV_WORDS),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W),
        .ROW_IDX_W(ROW_IDX_W),
        .KWORD_ADDR_W(KWORD_ADDR_W)
      ) u_engine (
        .clk             (clk),
        .rst             (rst),
        .load_weight_we  (load_commit[ei]),
        .load_weight_row (engine_load_cmd[LOAD_CMD_W-1 -: ROW_IDX_W]),
        .load_weight_addr(engine_load_cmd[VEC_W +: KWORD_ADDR_W]),
        .load_weight_data(engine_load_cmd[VEC_W-1:0]),
        .start           (eng_start[ei]),
        .sum_clear       (pending_sum_clear),
        .vector_word_valid(vec_valid_d),
        .vector_word_data(vec_rdata),
        .vector_word_addr(eng_vec_addr_unused[ei]),
        .vector_word_re  (eng_vec_re_unused[ei]),
        .busy            (engine_busy[ei]),
        .done            (engine_done[ei]),
        .read_row_idx    (rr_row),
        .read_row_data   (eng_row_data[ei])
      );

      assign eng_row_data_flat[(ei*ACC_W) +: ACC_W] = eng_row_data[ei];
    end
  endgenerate

  result_read_mux #(
    .ENGINES(ENGINES),
    .ROW_IDX_W(ROW_IDX_W),
    .ACC_W(ACC_W)
  ) u_read_mux (
    .clk              (clk),
    .rst              (rst),
    .req_valid        (read_req_fire),
    .req_engine       (rr_engine),
    .req_row          (rr_row),
    .eng_done         (done),
    .eng_busy         (busy),
    .eng_row_data_flat(eng_row_data_flat),
    .rsp_valid        (read_rsp_valid),
    .rsp_ready        (read_rsp_ready),
    .rsp_payload      (read_rsp_payload)
  );

endmodule
