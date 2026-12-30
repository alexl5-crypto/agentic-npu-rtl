module bf_gemv_engine #(
  parameter int ROWS    = 64,
  parameter int LANES   = 16,
  parameter int K_TOTAL = 512,
  parameter int K_WORDS = 32,
  parameter int ACC_W   = 48
) (
  input  logic                       clk,
  input  logic                       rst,
  input  logic                       start,
  input  logic                       clear_sums,
  output logic                       busy,
  output logic                       done,
  input  logic                       load_valid,
  input  logic [1:0]                 load_operand,
  input  logic [5:0]                 load_group,
  input  logic [4:0]                 load_addr,
  input  logic [16*LANES-1:0]        load_data,
  output logic                       load_ready,
  input  logic [$clog2(ROWS)-1:0]    read_row_index,
  output logic signed [ACC_W-1:0]    read_row_value,
  output logic                       acc_valid
);
  localparam int K_ADDR_W = $clog2(K_WORDS);
  localparam int K_CNT_W  = $clog2(K_WORDS+1);

  logic signed [ACC_W-1:0] acc_regs [0:ROWS-1];
  logic [16*LANES-1:0] weight_rd_word [0:ROWS-1];
  logic [16*LANES-1:0] vector_rd_word;

  logic run_read_en;
  logic [K_ADDR_W-1:0] run_k_addr;
  logic rd_valid;

  logic [K_CNT_W-1:0] issue_count;
  logic [K_CNT_W-1:0] write_count;

  logic signed [47:0] row_partial [0:ROWS-1];
  logic row_valid [0:ROWS-1];

  logic                load_cmd_valid_q;
  logic [1:0]          load_operand_q;
  logic [5:0]          load_group_q;
  logic [4:0]          load_addr_q;
  logic [16*LANES-1:0] load_data_q;

  assign load_ready = !busy;
  assign run_read_en = busy && (issue_count < K_WORDS);
  assign run_k_addr  = issue_count[K_ADDR_W-1:0];

  always_ff @(posedge clk) begin
    if (rst) begin
      load_cmd_valid_q <= 1'b0;
      load_operand_q   <= 2'b00;
      load_group_q     <= 6'd0;
      load_addr_q      <= 5'd0;
      load_data_q      <= '0;
    end else begin
      load_cmd_valid_q <= load_valid && load_ready;
      if (load_valid && load_ready) begin
        load_operand_q <= load_operand;
        load_group_q   <= load_group;
        load_addr_q    <= load_addr;
        load_data_q    <= load_data;
      end
    end
  end

  genvar r;
  generate
    for (r = 0; r < ROWS; r++) begin : gen_weight_banks
      (* ram_style = "block" *) logic [16*LANES-1:0] weight_mem [0:K_WORDS-1];
      wire weight_wr_en_local = load_cmd_valid_q && (load_operand_q == 2'b00) &&
                                (load_group_q == r[5:0]) && (load_addr_q < K_WORDS);

      always_ff @(posedge clk) begin
        if (weight_wr_en_local) begin
          weight_mem[load_addr_q] <= load_data_q;
        end
        if (run_read_en) begin
          weight_rd_word[r] <= weight_mem[run_k_addr];
        end
      end

      logic signed [16*32-1:0] products_packed;
      genvar l;
      for (l = 0; l < LANES; l++) begin : gen_lane_mul
        wire signed [15:0] w_lane = weight_rd_word[r][16*l +: 16];
        wire signed [15:0] v_lane = vector_rd_word[16*l +: 16];
        wire signed [31:0] p_lane = w_lane * v_lane;
        assign products_packed[32*l +: 32] = p_lane;
      end

      bf_reduce16_int32_to_int48 #(
        .LANES(LANES)
      ) u_reduce (
        .clk        (clk),
        .rst        (rst),
        .in_valid   (rd_valid),
        .in_products(products_packed),
        .out_valid  (row_valid[r]),
        .out_sum    (row_partial[r])
      );
    end
  endgenerate

  (* ram_style = "block" *) logic [16*LANES-1:0] vector_mem [0:K_WORDS-1];
  wire vector_wr_en_local = load_cmd_valid_q && (load_operand_q == 2'b01) &&
                            (load_group_q == 6'd0) && (load_addr_q < K_WORDS);

  always_ff @(posedge clk) begin
    if (vector_wr_en_local) begin
      vector_mem[load_addr_q] <= load_data_q;
    end
    if (run_read_en) begin
      vector_rd_word <= vector_mem[run_k_addr];
    end
  end

  always_ff @(posedge clk) begin
    integer i;
    if (rst) begin
      busy         <= 1'b0;
      done         <= 1'b0;
      acc_valid    <= 1'b0;
      issue_count  <= '0;
      write_count  <= '0;
      rd_valid     <= 1'b0;
      read_row_value <= '0;
    end else begin
      read_row_value <= acc_regs[read_row_index];

      if (start && !busy) begin
        busy        <= 1'b1;
        done        <= 1'b0;
        acc_valid   <= 1'b0;
        issue_count <= '0;
        write_count <= '0;
        rd_valid    <= 1'b0;
        if (clear_sums) begin
          for (i = 0; i < ROWS; i++) begin
            acc_regs[i] <= '0;
          end
        end
      end else if (busy) begin
        rd_valid <= run_read_en;

        if (run_read_en) begin
          issue_count <= issue_count + 1'b1;
        end

        if (row_valid[0]) begin
          for (i = 0; i < ROWS; i++) begin
            acc_regs[i] <= acc_regs[i] + $signed(row_partial[i]);
          end

          if (write_count == K_WORDS-1) begin
            busy      <= 1'b0;
            done      <= 1'b1;
            acc_valid <= 1'b1;
          end
          write_count <= write_count + 1'b1;
        end
      end else begin
        rd_valid <= 1'b0;
      end
    end
  end

endmodule
