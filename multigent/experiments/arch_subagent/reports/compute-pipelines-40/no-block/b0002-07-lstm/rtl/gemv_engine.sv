module gemv_engine #(
  parameter int ROWS      = 64,
  parameter int LANES     = 16,
  parameter int K_DEPTH   = 1024,
  parameter int ACC_WIDTH = 48
) (
  input  logic clk,
  input  logic rst,
  input  logic load_we,
  input  logic load_operand_sel,
  input  logic [5:0] load_row_idx,
  input  logic [((K_DEPTH/LANES)>1?$clog2(K_DEPTH/LANES):1)-1:0] load_addr,
  input  logic [255:0] load_data_word,
  input  logic start,
  input  logic sum_clear,
  input  logic [255:0] shared_vec_rd_data,
  output logic shared_vec_rd_en,
  output logic [((K_DEPTH/LANES)>1?$clog2(K_DEPTH/LANES):1)-1:0] shared_vec_rd_addr,
  output logic busy,
  output logic done,
  input  logic [5:0] accum_read_row,
  output logic signed [ACC_WIDTH-1:0] accum_read_data,
  output logic cmd_error
);

  localparam int K_WORDS   = K_DEPTH / LANES;
  localparam int ADDR_W    = (K_WORDS > 1) ? $clog2(K_WORDS) : 1;
  localparam int STEP_W    = (K_WORDS + 1 > 1) ? $clog2(K_WORDS + 1) : 1;
  localparam int PIPE_DRAIN= 7;
  localparam int DRAIN_W   = (PIPE_DRAIN + 1 > 1) ? $clog2(PIPE_DRAIN + 1) : 1;

  typedef enum logic [1:0] {
    ST_IDLE  = 2'd0,
    ST_RUN   = 2'd1,
    ST_DRAIN = 2'd2,
    ST_DONE  = 2'd3
  } state_t;

  state_t state;

  logic [STEP_W-1:0] issue_count;
  logic [DRAIN_W-1:0] drain_count;

  logic rd_issue;
  logic [ADDR_W-1:0] rd_issue_addr;
  logic rd_issue_d;
  logic prod_valid_reg;

  logic signed [ACC_WIDTH-1:0] row_accum [0:ROWS-1];

  logic [255:0] weight_rd_word [0:ROWS-1];
  logic signed [16*32-1:0] lane_products_reg [0:ROWS-1];
  logic tree_out_valid [0:ROWS-1];
  logic signed [36:0] tree_out_sum [0:ROWS-1];

  logic cmd_error_r;

  assign busy = (state == ST_RUN) || (state == ST_DRAIN);
  assign cmd_error = cmd_error_r;

  assign rd_issue = (state == ST_RUN) && (issue_count < K_WORDS);
  assign rd_issue_addr = issue_count[ADDR_W-1:0];

  assign shared_vec_rd_en   = rd_issue;
  assign shared_vec_rd_addr = rd_issue_addr;

  always_comb begin
    if (accum_read_row < ROWS) begin
      accum_read_data = row_accum[accum_read_row];
    end else begin
      accum_read_data = '0;
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      state <= ST_IDLE;
      done <= 1'b0;
      issue_count <= '0;
      drain_count <= '0;
      rd_issue_d <= 1'b0;
      prod_valid_reg <= 1'b0;
      cmd_error_r <= 1'b0;
      for (int r = 0; r < ROWS; r++) begin
        row_accum[r] <= '0;
      end
    end else begin
      rd_issue_d <= rd_issue;
      prod_valid_reg <= rd_issue_d;

      if (load_we && busy) begin
        cmd_error_r <= 1'b1;
      end
      if (load_we && load_operand_sel && ((load_row_idx >= ROWS) || (load_addr >= K_WORDS))) begin
        cmd_error_r <= 1'b1;
      end

      if (start && busy) begin
        cmd_error_r <= 1'b1;
      end

      if (start && !busy) begin
        state <= ST_RUN;
        done <= 1'b0;
        issue_count <= '0;
        drain_count <= '0;
        if (sum_clear) begin
          for (int r = 0; r < ROWS; r++) begin
            row_accum[r] <= '0;
          end
        end
      end else begin
        case (state)
          ST_IDLE: begin
            done <= 1'b0;
          end

          ST_RUN: begin
            if (rd_issue) begin
              issue_count <= issue_count + 1'b1;
              if (issue_count == K_WORDS-1) begin
                state <= ST_DRAIN;
                drain_count <= PIPE_DRAIN[DRAIN_W-1:0];
              end
            end
          end

          ST_DRAIN: begin
            if (drain_count != 0) begin
              drain_count <= drain_count - 1'b1;
              if (drain_count == 1) begin
                state <= ST_DONE;
                done <= 1'b1;
              end
            end
          end

          ST_DONE: begin
            done <= 1'b1;
          end

          default: begin
            state <= ST_IDLE;
            done <= 1'b0;
          end
        endcase
      end

      for (int r = 0; r < ROWS; r++) begin
        if (rd_issue_d) begin
          for (int l = 0; l < 16; l++) begin
            lane_products_reg[r][l*32 +: 32] <=
              $signed(shared_vec_rd_data[l*16 +: 16]) *
              $signed(weight_rd_word[r][l*16 +: 16]);
          end
        end
      end

      for (int r = 0; r < ROWS; r++) begin
        if (tree_out_valid[r]) begin
          row_accum[r] <= row_accum[r] +
                          $signed({{(ACC_WIDTH-37){tree_out_sum[r][36]}}, tree_out_sum[r]});
        end
      end
    end
  end

  for (genvar r = 0; r < ROWS; r++) begin : g_row_bank
    (* ram_style = "block" *) logic [255:0] weight_mem [0:K_WORDS-1];

    always_ff @(posedge clk) begin
      if (load_we && load_operand_sel && !busy && (load_row_idx == r[5:0]) && (load_addr < K_WORDS)) begin
        weight_mem[load_addr] <= load_data_word;
      end
      if (rd_issue) begin
        weight_rd_word[r] <= weight_mem[rd_issue_addr];
      end
    end

    dot16_reduce_tree u_reduce (
      .clk(clk),
      .rst(rst),
      .in_valid(prod_valid_reg),
      .lane_products(lane_products_reg[r]),
      .out_valid(tree_out_valid[r]),
      .out_sum(tree_out_sum[r])
    );
  end

endmodule
