module b0001_08_beamforming_top #(
  parameter int ENGINES     = 4,
  parameter int ROWS        = 64,
  parameter int LANES       = 16,
  parameter int K_TOTAL     = 512,
  parameter int K_WORDS     = 32,
  parameter int LOAD_DATA_W = 512,
  parameter int ACC_W       = 48,
  parameter int COMB_W      = 49
) (
  input  logic                   clk,
  input  logic                   rst,
  input  logic                   cmd_valid,
  output logic                   cmd_ready,
  input  logic [7:0]             cmd_payload,
  input  logic                   loader_valid,
  output logic                   loader_ready,
  input  logic [LOAD_DATA_W-1:0] load_data,
  input  logic [1:0]             load_engine,
  input  logic [1:0]             load_operand,
  input  logic [5:0]             load_group,
  input  logic [4:0]             load_addr,
  input  logic                   read_req_valid,
  output logic                   read_req_ready,
  input  logic [15:0]            read_req_payload,
  output logic                   read_rsp_valid,
  input  logic                   read_rsp_ready,
  output logic [63:0]            read_rsp_payload,
  output logic [ENGINES-1:0]     status_busy,
  output logic [ENGINES-1:0]     status_done,
  output logic [ENGINES-1:0]     status_error
);

  localparam int ROW_IDX_W = $clog2(ROWS);

  logic [ENGINES-1:0] eng_busy, eng_done, eng_acc_valid;
  logic [ENGINES-1:0] eng_load_ready;
  logic [ENGINES-1:0] eng_start_pulse;

  logic [ENGINES-1:0] eng_load_valid;
  logic [1:0]         eng_load_operand [0:ENGINES-1];
  logic [5:0]         eng_load_group   [0:ENGINES-1];
  logic [4:0]         eng_load_addr    [0:ENGINES-1];
  logic [16*LANES-1:0] eng_load_data   [0:ENGINES-1];

  logic signed [ACC_W-1:0] eng_read_row [0:ENGINES-1];

  logic [ROW_IDX_W-1:0] read_row_index_reg;
  logic [ROW_IDX_W-1:0] engine_read_index;

  logic combine_start_pulse;
  logic combine_busy, combine_done, complex_valid;
  logic [ROW_IDX_W-1:0] combine_src_row_index;
  logic signed [COMB_W-1:0] real_row, imag_row;

  logic mux_req_ready, mux_decode_error;
  logic mux_req_valid;

  logic pending_full_complex;
  logic combine_prep;

  logic cmd_fire, loader_fire, read_fire;
  logic cmd_reserved_illegal;
  logic [ENGINES-1:0] cmd_start_mask;
  logic cmd_all_selected_idle;

  logic load_engine_in_range;
  logic load_legal_fields;

  logic [2:0] rq_source;
  logic [1:0] rq_engine;
  logic [5:0] rq_row;
  logic [4:0] rq_hi;
  logic rq_source_legal;
  logic rq_engine_field_legal;
  logic rq_row_legal;
  logic rq_legal;
  logic rq_data_valid;

  logic [16*LANES-1:0] load_data_low;
  assign load_data_low = load_data[16*LANES-1:0];

  assign cmd_start_mask       = cmd_payload[3:0];
  assign cmd_reserved_illegal = (cmd_payload[7:5] != 3'b000);

  assign rq_source = read_req_payload[2:0];
  assign rq_engine = read_req_payload[4:3];
  assign rq_row    = read_req_payload[10:5];
  assign rq_hi     = read_req_payload[15:11];

  assign rq_source_legal = (rq_source == 3'b000) || (rq_source == 3'b100) || (rq_source == 3'b101);
  assign rq_engine_field_legal = ((rq_source == 3'b000) && (rq_engine < ENGINES)) ||
                                 ((rq_source != 3'b000) && (rq_engine == 2'b00));
  assign rq_row_legal = (rq_row < ROWS);
  assign rq_legal = rq_source_legal && rq_engine_field_legal && rq_row_legal && (rq_hi == 5'b00000);

  always_comb begin
    if (rq_source == 3'b000) begin
      rq_data_valid = eng_acc_valid[rq_engine];
    end else if ((rq_source == 3'b100) || (rq_source == 3'b101)) begin
      rq_data_valid = complex_valid;
    end else begin
      rq_data_valid = 1'b0;
    end
  end

  always_comb begin
    integer i;
    cmd_all_selected_idle = 1'b1;
    for (i = 0; i < ENGINES; i++) begin
      if (cmd_start_mask[i] && eng_busy[i]) cmd_all_selected_idle = 1'b0;
    end
  end

  assign cmd_ready = (!combine_busy) && (!combine_prep) && cmd_all_selected_idle;
  assign cmd_fire  = cmd_valid && cmd_ready;

  assign load_engine_in_range = (load_engine < ENGINES);
  assign loader_ready = load_engine_in_range ? eng_load_ready[load_engine] : 1'b0;
  assign loader_fire  = loader_valid && loader_ready;

  assign read_req_ready = (!combine_busy) && (!combine_prep) && mux_req_ready && (rq_data_valid || !rq_legal);
  assign read_fire      = read_req_valid && read_req_ready;
  assign mux_req_valid  = read_req_valid && read_req_ready && rq_legal && rq_data_valid;

  assign load_legal_fields = ((load_operand == 2'b00) && (load_group < ROWS) && (load_addr < K_WORDS)) ||
                             ((load_operand == 2'b01) && (load_group == 6'd0) && (load_addr < K_WORDS));

  always_comb begin
    integer i;
    for (i = 0; i < ENGINES; i++) begin
      eng_start_pulse[i]  = 1'b0;
      eng_load_valid[i]   = 1'b0;
      eng_load_operand[i] = 2'b00;
      eng_load_group[i]   = 6'd0;
      eng_load_addr[i]    = 5'd0;
      eng_load_data[i]    = '0;
    end

    if (cmd_fire && !cmd_reserved_illegal) begin
      for (i = 0; i < ENGINES; i++) begin
        if (cmd_start_mask[i]) eng_start_pulse[i] = 1'b1;
      end
    end

    if (loader_fire && load_legal_fields) begin
      eng_load_valid[load_engine]   = 1'b1;
      eng_load_operand[load_engine] = load_operand;
      eng_load_group[load_engine]   = load_group;
      eng_load_addr[load_engine]    = load_addr;
      eng_load_data[load_engine]    = load_data_low;
    end
  end

  always_comb begin
    if (combine_prep || combine_busy) begin
      engine_read_index = combine_src_row_index;
    end else if (read_req_valid && read_req_ready && rq_legal && rq_data_valid) begin
      engine_read_index = rq_row[ROW_IDX_W-1:0];
    end else begin
      engine_read_index = read_row_index_reg;
    end
  end

  wire all_done = &eng_done;

  always_ff @(posedge clk) begin
    if (rst) begin
      status_error         <= '0;
      read_row_index_reg   <= '0;
      pending_full_complex <= 1'b0;
      combine_prep         <= 1'b0;
      combine_start_pulse  <= 1'b0;
    end else begin
      combine_start_pulse <= 1'b0;

      if (cmd_fire) begin
        if (cmd_reserved_illegal) begin
          status_error <= {ENGINES{1'b1}};
        end else begin
          pending_full_complex <= (cmd_start_mask == {ENGINES{1'b1}});
        end
      end

      if (loader_valid && !loader_ready) begin
        if (load_engine_in_range) status_error[load_engine] <= 1'b1;
        else status_error <= {ENGINES{1'b1}};
      end

      if (loader_fire && !load_legal_fields) begin
        status_error[load_engine] <= 1'b1;
      end

      if (read_fire) begin
        if (!rq_legal) begin
          status_error <= {ENGINES{1'b1}};
        end else if (rq_data_valid) begin
          read_row_index_reg <= rq_row[ROW_IDX_W-1:0];
        end
      end

      if (mux_decode_error) begin
        status_error <= {ENGINES{1'b1}};
      end

      if (pending_full_complex && all_done && !combine_busy && !combine_prep) begin
        combine_prep <= 1'b1;
      end else if (combine_prep) begin
        combine_start_pulse  <= 1'b1;
        combine_prep         <= 1'b0;
        pending_full_complex <= 1'b0;
      end
    end
  end

  genvar g;
  generate
    for (g = 0; g < ENGINES; g++) begin : gen_engines
      bf_gemv_engine #(
        .ROWS   (ROWS),
        .LANES  (LANES),
        .K_TOTAL(K_TOTAL),
        .K_WORDS(K_WORDS),
        .ACC_W  (ACC_W)
      ) u_engine (
        .clk          (clk),
        .rst          (rst),
        .start        (eng_start_pulse[g]),
        .clear_sums   (cmd_payload[4]),
        .busy         (eng_busy[g]),
        .done         (eng_done[g]),
        .load_valid   (eng_load_valid[g]),
        .load_operand (eng_load_operand[g]),
        .load_group   (eng_load_group[g]),
        .load_addr    (eng_load_addr[g]),
        .load_data    (eng_load_data[g]),
        .load_ready   (eng_load_ready[g]),
        .read_row_index(engine_read_index),
        .read_row_value(eng_read_row[g]),
        .acc_valid    (eng_acc_valid[g])
      );
    end
  endgenerate

  bf_complex_combiner #(
    .ROWS  (ROWS),
    .ACC_W (ACC_W),
    .COMB_W(COMB_W)
  ) u_combiner (
    .clk          (clk),
    .rst          (rst),
    .start_combine(combine_start_pulse),
    .s0_row       (eng_read_row[0]),
    .s1_row       (eng_read_row[1]),
    .s2_row       (eng_read_row[2]),
    .s3_row       (eng_read_row[3]),
    .src_row_index(combine_src_row_index),
    .combine_busy (combine_busy),
    .combine_done (combine_done),
    .read_row_index(read_row_index_reg),
    .real_row     (real_row),
    .imag_row     (imag_row),
    .complex_valid(complex_valid)
  );

  bf_result_read_mux #(
    .ROWS  (ROWS),
    .ACC_W (ACC_W),
    .COMB_W(COMB_W)
  ) u_read_mux (
    .clk         (clk),
    .rst         (rst),
    .req_valid   (mux_req_valid),
    .req_ready   (mux_req_ready),
    .req_payload (read_req_payload),
    .eng0_row    (eng_read_row[0]),
    .eng1_row    (eng_read_row[1]),
    .eng2_row    (eng_read_row[2]),
    .eng3_row    (eng_read_row[3]),
    .real_row    (real_row),
    .imag_row    (imag_row),
    .rsp_valid   (read_rsp_valid),
    .rsp_ready   (read_rsp_ready),
    .rsp_payload (read_rsp_payload),
    .decode_error(mux_decode_error)
  );

  assign status_busy = eng_busy;
  assign status_done = eng_done;

endmodule
