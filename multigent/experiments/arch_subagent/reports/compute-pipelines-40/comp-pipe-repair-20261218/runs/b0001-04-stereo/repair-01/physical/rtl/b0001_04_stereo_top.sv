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
  wire [NUM_ENGINES-1:0] reply_valid;
  wire [63:0] reply_data [0:NUM_ENGINES-1];
  logic pending,owner;
  wire launch_all=in_start_valid && out_start_ready;
  wire take_read=in_resreq_valid && out_resreq_ready;
  wire read_legal=in_resreq_index<12'(GEMM_ROWS*GEMM_COLS);

  assign out_start_ready=!rst && !(|(in_start_mask & out_busy));
  assign out_load_ready=!rst && !out_busy[in_load_engine];
  assign out_resreq_ready=!rst && !pending && read_legal && out_done[in_resreq_engine];
  assign out_resp_valid=!rst && pending && reply_valid[owner];
  assign out_resp_data=reply_data[owner];

  always_ff @(posedge clk) begin
      if(rst) begin
          pending<=0;
          owner<=0;
          out_error_sticky<=0;
      end else begin
          if(take_read) begin
              pending<=1;
              owner<=in_resreq_engine;
          end else if(out_resp_valid && in_resp_ready) pending<=0;
          if(launch_all && in_start_mask==0) out_error_sticky<=1;
      end
  end
  for(genvar e=0;e<NUM_ENGINES;e++) begin : GEN_ENGINE
      wire write_here=in_load_valid && !rst && !out_busy[e] && in_load_engine==e[0];
      cp_wave_stereo_engine #(.ROWS(GEMM_ROWS),.COLS(GEMM_COLS),.K(GEMM_K),
          .RUN_EDGES(GEMM_K+GEMM_ROWS+GEMM_COLS+PIPE_DRAIN-1),.PAD_COLUMNS(0)) u_engine (
          .clk,.rst,.wr(write_here),.operand_b(in_load_operand),.group_hi(in_load_group),
          .addr(in_load_k_addr),.load_data(in_load_data),
          .launch(launch_all && in_start_mask[e]),.fresh(in_start_sum_clear_mask[e]),
          .busy(out_busy[e]),.done(out_done[e]),
          .read_fire(take_read && in_resreq_engine==e[0]),.read_index(in_resreq_index),
          .response_valid(reply_valid[e]),.response_ready(pending && owner==e[0] && in_resp_ready),
          .response(reply_data[e]));
  end
endmodule
