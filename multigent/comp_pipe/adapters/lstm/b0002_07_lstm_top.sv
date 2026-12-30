module b0002_07_lstm_top #(
  parameter int NUM_ENGINES    = 4,
  parameter int ROWS           = 64,
  parameter int LANES          = 16,
  parameter int K_DEPTH        = 1024,
  parameter int ACC_WIDTH      = 48,
  parameter int LOAD_DATA_WIDTH= 512,
  parameter int RESULT_WIDTH   = 64
) (
  input  logic                         clk,
  input  logic                         rst,
  input  logic                         load_ctrl_valid,
  output logic                         load_ctrl_ready,
  input  logic [15:0]                  load_ctrl_payload,
  input  logic                         load_data_valid,
  output logic                         load_data_ready,
  input  logic [LOAD_DATA_WIDTH-1:0]   load_data_payload,
  input  logic                         start_cmd_valid,
  output logic                         start_cmd_ready,
  input  logic [4:0]                   start_cmd_payload,
  input  logic                         result_req_valid,
  output logic                         result_req_ready,
  input  logic [7:0]                   result_req_payload,
  output logic                         result_resp_valid,
  input  logic                         result_resp_ready,
  output logic signed [RESULT_WIDTH-1:0] result_resp_payload,
  output logic [NUM_ENGINES-1:0]      engine_busy,
  output logic [NUM_ENGINES-1:0]      engine_done,
  output logic                         resp_error
);

  localparam int K_WORDS = K_DEPTH / LANES;
  localparam int ADDR_W  = (K_WORDS > 1) ? $clog2(K_WORDS) : 1;

  logic [NUM_ENGINES-1:0] eng_load_we;
  logic [NUM_ENGINES-1:0] eng_start;
  logic [NUM_ENGINES-1:0] eng_cmd_error;

  logic [NUM_ENGINES-1:0] vec_rd_en;
  logic [NUM_ENGINES-1:0][ADDR_W-1:0] vec_rd_addr;
  logic [NUM_ENGINES-1:0][255:0] vec_rd_data;

  logic signed [ACC_WIDTH-1:0] eng_accum_read_data [0:NUM_ENGINES-1];

  logic [1:0] load_engine_id;
  logic       load_operand_sel;
  logic [5:0] load_group_idx;
  logic [6:0] load_word_addr_raw;
  logic [ADDR_W-1:0] load_word_addr;

  logic load_pair_accept;
  logic load_engine_legal;
  logic load_addr_legal;
  logic load_row_legal;
  logic load_group_legal;
  logic load_engine_idle;
  logic load_is_legal;

  logic [NUM_ENGINES-1:0] vec_load_we;

  logic start_accept;

  logic signed [RESULT_WIDTH-1:0] resp_p1;
  logic resp_e1;
  logic resp_v1;

  logic resp_v0;
  logic resp_e0;
  logic [1:0] resp_eng0;
  logic signed [ACC_WIDTH-1:0] resp_accum0 [0:NUM_ENGINES-1];

  logic s1_can_shift;
  logic s0_can_accept;
  logic req_accept;

  logic [1:0] req_engine_id;
  logic [5:0] req_row_idx;
  logic req_engine_legal;
  logic req_row_legal;
  logic req_is_legal;
  logic req_busy;
  logic req_error_new;

  logic signed [ACC_WIDTH-1:0] s0_sel_accum;
  logic signed [RESULT_WIDTH-1:0] s0_payload;

  logic sticky_cmd_error;

  assign load_engine_id   = load_ctrl_payload[1:0];
  assign load_operand_sel = load_ctrl_payload[2];
  assign load_group_idx   = load_ctrl_payload[8:3];
  assign load_word_addr_raw = load_ctrl_payload[15:9];
  assign load_word_addr   = load_word_addr_raw[ADDR_W-1:0];

  assign load_engine_legal = (load_engine_id < NUM_ENGINES);
  assign load_addr_legal   = (load_word_addr_raw < K_WORDS);
  assign load_row_legal    = (load_group_idx < ROWS);
  assign load_group_legal  = load_operand_sel ? load_row_legal : (load_group_idx == 6'd0);
  assign load_engine_idle  = load_engine_legal ? (~engine_busy[load_engine_id]) : 1'b0;
  assign load_is_legal     = load_engine_legal && load_addr_legal && load_group_legal && load_engine_idle;

  assign load_ctrl_ready = (~rst) && load_data_valid;
  assign load_data_ready = (~rst) && load_ctrl_valid;
  assign load_pair_accept = load_ctrl_valid && load_ctrl_ready && load_data_valid && load_data_ready;

  always_comb begin
    eng_load_we = '0;
    vec_load_we = '0;
    if (load_pair_accept && load_is_legal) begin
      eng_load_we[load_engine_id] = 1'b1;
      if (!load_operand_sel) begin
        vec_load_we[load_engine_id] = 1'b1;
      end
    end
  end

  assign start_cmd_ready = ~rst;
  assign start_accept    = start_cmd_valid && start_cmd_ready;

  always_comb begin
    eng_start = '0;
    if (start_accept) begin
      for (int e = 0; e < NUM_ENGINES; e++) begin
        if (start_cmd_payload[e] && !engine_busy[e]) begin
          eng_start[e] = 1'b1;
        end
      end
    end
  end

  assign req_engine_id    = result_req_payload[1:0];
  assign req_row_idx      = result_req_payload[7:2];
  assign req_engine_legal = (req_engine_id < NUM_ENGINES);
  assign req_row_legal    = (req_row_idx < ROWS);
  assign req_is_legal     = req_engine_legal && req_row_legal;
  assign req_busy         = req_engine_legal ? engine_busy[req_engine_id] : 1'b1;
  assign req_error_new    = (!req_is_legal) || req_busy;

  always_comb begin
    s0_sel_accum = '0;
    for (int e = 0; e < NUM_ENGINES; e++) begin
      if (resp_eng0 == e[1:0]) begin
        s0_sel_accum = resp_accum0[e];
      end
    end
  end

  assign s0_payload = {{(RESULT_WIDTH-ACC_WIDTH){s0_sel_accum[ACC_WIDTH-1]}}, s0_sel_accum};

  assign s1_can_shift  = (~resp_v1) || (resp_v1 && result_resp_ready);
  assign s0_can_accept = (~resp_v0) || (resp_v0 && s1_can_shift);

  assign result_req_ready = (~rst) && s0_can_accept;
  assign req_accept       = result_req_valid && result_req_ready;

  assign result_resp_valid   = resp_v1;
  assign result_resp_payload = resp_p1;
  assign resp_error          = sticky_cmd_error | (resp_v1 && resp_e1);

  always_ff @(posedge clk) begin
    if (rst) begin
      resp_v0 <= 1'b0;
      resp_e0 <= 1'b0;
      resp_eng0 <= '0;
      for (int e = 0; e < NUM_ENGINES; e++) begin
        resp_accum0[e] <= '0;
      end

      resp_v1 <= 1'b0;
      resp_p1 <= '0;
      resp_e1 <= 1'b0;
      sticky_cmd_error <= 1'b0;
    end else begin
      if (s1_can_shift) begin
        resp_v1 <= resp_v0;
        resp_e1 <= resp_e0;
        resp_p1 <= resp_e0 ? '0 : s0_payload;
        resp_v0 <= 1'b0;
      end

      if (req_accept) begin
        resp_v0 <= 1'b1;
        resp_e0 <= req_error_new;
        resp_eng0 <= req_engine_id;
        for (int e = 0; e < NUM_ENGINES; e++) begin
          resp_accum0[e] <= eng_accum_read_data[e];
        end
      end

      if (load_pair_accept && !load_is_legal) begin
        sticky_cmd_error <= 1'b1;
      end

      if (start_accept) begin
        for (int e = 0; e < NUM_ENGINES; e++) begin
          if (start_cmd_payload[e] && engine_busy[e]) begin
            sticky_cmd_error <= 1'b1;
          end
        end
      end

      if (req_accept && !req_is_legal) begin
        sticky_cmd_error <= 1'b1;
      end

      if (|eng_cmd_error) begin
        sticky_cmd_error <= 1'b1;
      end
    end
  end

  for (genvar e = 0; e < NUM_ENGINES; e++) begin : g_vec_bank
    (* ram_style = "block" *) logic [255:0] vec_mem [0:K_WORDS-1];

    always_ff @(posedge clk) begin
      if (vec_load_we[e]) begin
        vec_mem[load_word_addr] <= load_data_payload[255:0];
      end
      if (vec_rd_en[e]) begin
        vec_rd_data[e] <= vec_mem[vec_rd_addr[e]];
      end
    end
  end

  for (genvar e = 0; e < NUM_ENGINES; e++) begin : g_engines
    gemv_engine #(
      .ROWS(ROWS),
      .LANES(LANES),
      .K_DEPTH(K_DEPTH),
      .ACC_WIDTH(ACC_WIDTH)
    ) u_engine (
      .clk(clk),
      .rst(rst),
      .load_we(eng_load_we[e]),
      .load_operand_sel(load_operand_sel),
      .load_row_idx(load_group_idx),
      .load_addr(load_word_addr),
      .load_data_word(load_data_payload[255:0]),
      .start(eng_start[e]),
      .sum_clear(start_cmd_payload[4]),
      .shared_vec_rd_data(vec_rd_data[e]),
      .shared_vec_rd_en(vec_rd_en[e]),
      .shared_vec_rd_addr(vec_rd_addr[e]),
      .busy(engine_busy[e]),
      .done(engine_done[e]),
      .accum_read_row(req_row_idx),
      .accum_read_data(eng_accum_read_data[e]),
      .cmd_error(eng_cmd_error[e])
    );
  end

endmodule
