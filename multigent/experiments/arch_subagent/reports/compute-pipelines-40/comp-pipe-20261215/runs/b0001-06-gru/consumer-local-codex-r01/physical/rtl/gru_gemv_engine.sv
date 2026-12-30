module gru_gemv_engine #(
  parameter int ROWS         = 96,
  parameter int LANES        = 16,
  parameter int K            = 512,
  parameter int KV_WORDS     = 32,
  parameter int DATA_W       = 16,
  parameter int ACC_W        = 48,
  parameter int ROW_IDX_W    = 7,
  parameter int KWORD_ADDR_W = 5
) (
  input  logic                           clk,
  input  logic                           rst,
  input  logic                           load_weight_accept,
  input  logic [ROW_IDX_W-1:0]           load_weight_row,
  input  logic [KWORD_ADDR_W-1:0]        load_weight_addr,
  input  logic [LANES*DATA_W-1:0]        load_weight_data,
  input  logic                           start,
  input  logic                           sum_clear,
  input  logic                           vector_word_valid,
  input  logic [LANES*DATA_W-1:0]        vector_word_data,
  output logic [KWORD_ADDR_W-1:0]        vector_word_addr,
  output logic                           vector_word_re,
  output logic                           busy,
  output logic                           done,
  input  logic [ROW_IDX_W-1:0]           read_row_idx,
  output logic signed [ACC_W-1:0]        read_row_data
);

  localparam int VEC_W = LANES * DATA_W;
  localparam int CNT_W = $clog2(KV_WORDS + 1);

  localparam int READ_GROUP_SIZE = 8;
  localparam int READ_NUM_GROUPS = (ROWS + READ_GROUP_SIZE - 1) / READ_GROUP_SIZE;
  localparam int READ_LCL_W = $clog2(READ_GROUP_SIZE);
  localparam int READ_GRP_W = $clog2(READ_NUM_GROUPS);

  logic [KWORD_ADDR_W:0] issue_cnt;
  logic [CNT_W-1:0]      accum_cnt;

  logic weight_re;
  logic [KWORD_ADDR_W-1:0] weight_raddr;

  assign weight_re      = busy && (issue_cnt < KV_WORDS);
  assign weight_raddr   = issue_cnt[KWORD_ADDR_W-1:0];
  assign vector_word_re = weight_re;
  assign vector_word_addr = weight_raddr;

  logic [ROWS-1:0][VEC_W-1:0] weight_word;
  logic [ROWS-1:0]            row_sum_valid;
  logic signed [ROWS-1:0][ACC_W-1:0] row_sum;
  logic signed [ROWS-1:0][ACC_W-1:0] row_accum;

  localparam int ROWS_PER_FEED = 8;
  localparam int FEED_GROUPS = (ROWS + ROWS_PER_FEED - 1) / ROWS_PER_FEED;
  logic [FEED_GROUPS-1:0] group_valid;
  logic [FEED_GROUPS*VEC_W-1:0] group_vector;
  cp_operand_broadcast #(.WORD_W(VEC_W), .GROUPS(FEED_GROUPS)) u_vector_feed (
    .clk(clk), .rst(rst), .in_valid(busy && vector_word_valid),
    .in_word(vector_word_data), .group_valid(group_valid), .group_words(group_vector)
  );

  logic partial_valid;
  assign partial_valid = row_sum_valid[0];

  localparam int ROWS_PER_LOAD_GROUP = 8;
  localparam int LOAD_GROUPS = (ROWS + ROWS_PER_LOAD_GROUP - 1) / ROWS_PER_LOAD_GROUP;
  localparam int LOAD_GROUP_SHIFT = $clog2(ROWS_PER_LOAD_GROUP);
  logic [ROWS_PER_LOAD_GROUP-1:0] load_row_write [LOAD_GROUPS];
  logic [KWORD_ADDR_W-1:0] load_group_addr [LOAD_GROUPS];
  logic [VEC_W-1:0] load_group_data [LOAD_GROUPS];

  for (genvar group = 0; group < LOAD_GROUPS; group++) begin : g_weight_load
    logic capture;
    logic [ROWS_PER_LOAD_GROUP-1:0] row_write_q = '0;
    (* keep = "yes", equivalent_register_removal = "no" *)
    logic [KWORD_ADDR_W-1:0] addr_q;
    (* keep = "yes", equivalent_register_removal = "no" *)
    logic [VEC_W-1:0] data_q;

    assign capture = load_weight_accept &&
                     ((load_weight_row >> LOAD_GROUP_SHIFT) == ROW_IDX_W'(group));

    always_ff @(posedge clk) begin
      // The accepted packet drains even during reset or a simultaneous start.
      row_write_q <= capture ? (ROWS_PER_LOAD_GROUP'(1) << (load_weight_row % ROWS_PER_LOAD_GROUP)) : '0;
      if (capture) begin
        addr_q <= load_weight_addr;
        data_q <= load_weight_data;
      end
    end

    assign load_row_write[group] = row_write_q;
    assign load_group_addr[group] = addr_q;
    assign load_group_data[group] = data_q;
  end

  genvar r;
  generate
    for (r = 0; r < ROWS; r++) begin : g_row
      localparam int FEED_GROUP = r / ROWS_PER_FEED;
      localparam int LOAD_GROUP = r / ROWS_PER_LOAD_GROUP;
      localparam int LOAD_ROW = r % ROWS_PER_LOAD_GROUP;
      logic [VEC_W-1:0] weight_aligned0, weight_aligned1;
      // Global vector issue starts one edge after the local weight issue.
      // The second register aligns the weight with the grouped vector cut.
      always_ff @(posedge clk) begin
        weight_aligned0 <= weight_word[r];
        weight_aligned1 <= weight_aligned0;
      end
      sync_word_bank #(
        .WIDTH(VEC_W),
        .DEPTH(KV_WORDS),
        .ADDR_W(KWORD_ADDR_W),
        .RAM_STYLE("block")
      ) u_wbank (
        .clk   (clk),
        .we    (load_row_write[LOAD_GROUP][LOAD_ROW]),
        .waddr (load_group_addr[LOAD_GROUP]),
        .wdata (load_group_data[LOAD_GROUP]),
        .re    (weight_re),
        .raddr (weight_raddr),
        .rdata (weight_word[r])
      );

      dot16_reduce48 #(
        .LANES (LANES),
        .DATA_W(DATA_W),
        .PROD_W(32),
        .ACC_W (ACC_W)
      ) u_dot (
        .clk      (clk),
        .en       (group_valid[FEED_GROUP]),
        .a_vec    (weight_aligned1),
        .b_vec    (group_vector[FEED_GROUP*VEC_W +: VEC_W]),
        .sum_out  (row_sum[r]),
        .sum_valid(row_sum_valid[r])
      );
    end
  endgenerate

  integer i;
  always_ff @(posedge clk) begin
    if (rst) begin
      busy     <= 1'b0;
      done     <= 1'b0;
      issue_cnt<= '0;
      accum_cnt<= '0;
    end else begin
      if (start && !busy) begin
        busy      <= 1'b1;
        done      <= 1'b0;
        issue_cnt <= '0;
        accum_cnt <= '0;
        if (sum_clear) begin
          for (i = 0; i < ROWS; i = i + 1)
            row_accum[i] <= '0;
        end
      end else begin
        if (busy && (issue_cnt < KV_WORDS))
          issue_cnt <= issue_cnt + 1'b1;

        for (i = 0; i < ROWS; i = i + 1) begin
          if (row_sum_valid[i])
            row_accum[i] <= row_accum[i] + row_sum[i];
        end

        if (busy && partial_valid) begin
          if (accum_cnt == KV_WORDS-1) begin
            busy     <= 1'b0;
            done     <= 1'b1;
            accum_cnt<= accum_cnt;
          end else begin
            accum_cnt <= accum_cnt + 1'b1;
          end
        end
      end
    end
  end

  logic [READ_LCL_W-1:0] read_lcl_idx;
  logic [READ_GRP_W-1:0] read_grp_idx_comb;
  logic [READ_GRP_W-1:0] read_grp_idx_reg;
  logic signed [ACC_W-1:0] group_sel_comb [0:READ_NUM_GROUPS-1];
  logic signed [ACC_W-1:0] group_sel_reg  [0:READ_NUM_GROUPS-1];

  integer g;
  integer l;
  always_comb begin
    read_lcl_idx    = read_row_idx[READ_LCL_W-1:0];
    read_grp_idx_comb = read_row_idx[ROW_IDX_W-1:READ_LCL_W];

    for (g = 0; g < READ_NUM_GROUPS; g = g + 1) begin
      group_sel_comb[g] = '0;
      for (l = 0; l < READ_GROUP_SIZE; l = l + 1) begin
        if (((g*READ_GROUP_SIZE + l) < ROWS) && (read_lcl_idx == l[READ_LCL_W-1:0]))
          group_sel_comb[g] = row_accum[g*READ_GROUP_SIZE + l];
      end
    end
  end

  always_ff @(posedge clk) begin
    for (g = 0; g < READ_NUM_GROUPS; g = g + 1)
      group_sel_reg[g] <= group_sel_comb[g];
    read_grp_idx_reg <= read_grp_idx_comb;
  end

  always_comb begin
    read_row_data = '0;
    if (read_grp_idx_reg < READ_NUM_GROUPS)
      read_row_data = group_sel_reg[read_grp_idx_reg];
  end

endmodule
