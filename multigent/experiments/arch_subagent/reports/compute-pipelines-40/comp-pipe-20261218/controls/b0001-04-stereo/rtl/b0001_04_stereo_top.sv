module b0001_04_stereo_top #(
  parameter int NUM_ENGINES  = 2,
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

  input  logic                               in_load_valid,
  output logic                               out_load_ready,
  input  logic [LOAD_DATA_W-1:0]             in_load_data,
  input  logic [$clog2(NUM_ENGINES)-1:0]     in_load_engine,
  input  logic                               in_load_operand,
  input  logic                               in_load_group,
  input  logic [$clog2(GEMM_K)-1:0]          in_load_k_addr,

  input  logic                               in_start_valid,
  output logic                               out_start_ready,
  input  logic [NUM_ENGINES-1:0]             in_start_mask,
  input  logic [NUM_ENGINES-1:0]             in_start_sum_clear_mask,

  input  logic                               in_resreq_valid,
  output logic                               out_resreq_ready,
  input  logic [$clog2(NUM_ENGINES)-1:0]     in_resreq_engine,
  input  logic [$clog2(GEMM_ROWS*GEMM_COLS)-1:0] in_resreq_index,

  output logic                               out_resp_valid,
  input  logic                               in_resp_ready,
  output logic [63:0]                        out_resp_data,

  output logic [NUM_ENGINES-1:0]             out_busy,
  output logic [NUM_ENGINES-1:0]             out_done,
  output logic                               out_error_sticky
);

  localparam int ENG_W = (NUM_ENGINES <= 1) ? 1 : $clog2(NUM_ENGINES);

  logic [NUM_ENGINES-1:0] eng_load_ready;
  logic [NUM_ENGINES-1:0] eng_busy;
  logic [NUM_ENGINES-1:0] eng_done;
  logic [NUM_ENGINES-1:0] eng_error_set;

  logic [NUM_ENGINES-1:0] eng_resreq_ready;
  logic [NUM_ENGINES-1:0] eng_resreq_valid;
  logic [NUM_ENGINES-1:0] eng_resp_valid;
  logic [63:0]            eng_resp_data [0:NUM_ENGINES-1];
  logic [NUM_ENGINES-1:0] eng_resp_ready;

  logic [NUM_ENGINES-1:0] start_pulse;

  logic load_engine_valid;
  logic resreq_engine_valid;
  logic selected_load_ready;
  logic selected_resreq_ready;

  logic start_selected_all_idle;
  logic start_accept;

  logic resreq_pending;
  logic [ENG_W-1:0] pending_engine;

  always_comb begin
    load_engine_valid = ($unsigned(in_load_engine) < $unsigned(NUM_ENGINES));
    if (load_engine_valid) begin
      selected_load_ready = eng_load_ready[in_load_engine];
    end else begin
      selected_load_ready = 1'b1;
    end
    out_load_ready = selected_load_ready;
  end

  always_comb begin
    start_selected_all_idle = 1'b1;
    for (int i = 0; i < NUM_ENGINES; i++) begin
      if (in_start_mask[i] && eng_busy[i]) begin
        start_selected_all_idle = 1'b0;
      end
    end
    out_start_ready = (in_start_mask == '0) ? 1'b1 : start_selected_all_idle;
    start_accept = in_start_valid && out_start_ready;
  end

  always_comb begin
    resreq_engine_valid = ($unsigned(in_resreq_engine) < $unsigned(NUM_ENGINES));
    if (resreq_engine_valid) begin
      selected_resreq_ready = eng_resreq_ready[in_resreq_engine];
    end else begin
      selected_resreq_ready = 1'b1;
    end
    out_resreq_ready = (!resreq_pending) && selected_resreq_ready;
  end

  always_comb begin
    for (int i = 0; i < NUM_ENGINES; i++) begin
      start_pulse[i]       = start_accept && in_start_mask[i];
      eng_resreq_valid[i]  = in_resreq_valid && out_resreq_ready && resreq_engine_valid &&
                             (in_resreq_engine == ENG_W'(i));
      eng_resp_ready[i]    = 1'b0;
    end
    if (resreq_pending) begin
      eng_resp_ready[pending_engine] = in_resp_ready;
    end
  end

  always_comb begin
    out_resp_valid = 1'b0;
    out_resp_data  = 64'd0;
    if (resreq_pending) begin
      out_resp_valid = eng_resp_valid[pending_engine];
      out_resp_data  = eng_resp_data[pending_engine];
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      resreq_pending    <= 1'b0;
      pending_engine    <= '0;
      out_error_sticky  <= 1'b0;
    end else begin
      for (int i = 0; i < NUM_ENGINES; i++) begin
        if (eng_error_set[i]) out_error_sticky <= 1'b1;
      end

      if (in_load_valid && out_load_ready && !load_engine_valid) begin
        out_error_sticky <= 1'b1;
      end
      if (start_accept && (in_start_mask == '0)) begin
        out_error_sticky <= 1'b1;
      end
      if (in_resreq_valid && out_resreq_ready && !resreq_engine_valid) begin
        out_error_sticky <= 1'b1;
      end

      if (!resreq_pending) begin
        if (in_resreq_valid && out_resreq_ready && resreq_engine_valid) begin
          resreq_pending <= 1'b1;
          pending_engine <= in_resreq_engine;
        end
      end else begin
        if (out_resp_valid && in_resp_ready) begin
          resreq_pending <= 1'b0;
        end
      end
    end
  end

  assign out_busy = eng_busy;
  assign out_done = eng_done;

  genvar g;
  generate
    for (g = 0; g < NUM_ENGINES; g++) begin : GEN_ENGINE
      stereo_gemm_engine #(
        .GEMM_ROWS(GEMM_ROWS),
        .GEMM_COLS(GEMM_COLS),
        .GEMM_K(GEMM_K),
        .IN_W(IN_W),
        .PROD_W(PROD_W),
        .ACC_W(ACC_W),
        .LOAD_DATA_W(LOAD_DATA_W),
        .PIPE_DRAIN(PIPE_DRAIN),
        .READ_RSP_LAT(READ_RSP_LAT)
      ) u_engine (
        .clk         (clk),
        .rst         (rst),
        .load_valid  (in_load_valid && (in_load_engine == ENG_W'(g))),
        .load_ready  (eng_load_ready[g]),
        .load_operand(in_load_operand),
        .load_group  (in_load_group),
        .load_k_addr (in_load_k_addr),
        .load_data   (in_load_data),
        .start_pulse (start_pulse[g]),
        .sum_clear   (in_start_sum_clear_mask[g]),
        .busy        (eng_busy[g]),
        .done        (eng_done[g]),
        .error_set   (eng_error_set[g]),
        .resreq_valid(eng_resreq_valid[g]),
        .resreq_ready(eng_resreq_ready[g]),
        .resreq_index(in_resreq_index),
        .resp_valid  (eng_resp_valid[g]),
        .resp_ready  (eng_resp_ready[g]),
        .resp_data   (eng_resp_data[g])
      );
    end
  endgenerate

endmodule
