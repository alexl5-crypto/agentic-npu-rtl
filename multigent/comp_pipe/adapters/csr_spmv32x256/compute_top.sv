module compute_top #(
  parameter int unsigned P_ROW_COUNT    = 32,
  parameter int unsigned P_COL_COUNT    = 256,
  parameter int unsigned P_ROW_PTR_COUNT= 33,
  parameter int unsigned P_MAX_NNZ      = 512,
  parameter int unsigned P_LANES        = 4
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

  logic busy_i;
  logic load_fire;
  logic start_fire;

  logic [5:0] row_ptr_read_addr0;
  logic [9:0] row_ptr_read_data0;

  logic [8:0] nz_read_addr0, nz_read_addr1, nz_read_addr2, nz_read_addr3;
  logic signed [15:0] nz_val0, nz_val1, nz_val2, nz_val3;
  logic [7:0] nz_col0, nz_col1, nz_col2, nz_col3;
  logic [7:0] x_read_addr0, x_read_addr1, x_read_addr2, x_read_addr3;
  logic signed [15:0] x_val0, x_val1, x_val2, x_val3;

  assign load_ready  = (!rst) && (!busy_i);
  assign start_ready = (!rst) && (!busy_i) && (!load_valid);

  assign load_fire  = load_valid  && load_ready;
  assign start_fire = start_valid && start_ready;

  assign busy = busy_i;

  cfg_store #(
    .P_ROW_COUNT(P_ROW_COUNT),
    .P_COL_COUNT(P_COL_COUNT),
    .P_ROW_PTR_COUNT(P_ROW_PTR_COUNT),
    .P_MAX_NNZ(P_MAX_NNZ),
    .P_LANES(P_LANES)
  ) u_cfg_store (
    .clk(clk),
    .rst(rst),
    .load_fire(load_fire),
    .load_kind(load_kind),
    .load_addr(load_addr),
    .load_data(load_data),
    .row_ptr_read_addr0(row_ptr_read_addr0),
    .row_ptr_read_data0(row_ptr_read_data0),
    .nz_read_addr0(nz_read_addr0),
    .nz_read_addr1(nz_read_addr1),
    .nz_read_addr2(nz_read_addr2),
    .nz_read_addr3(nz_read_addr3),
    .nz_val0(nz_val0),
    .nz_val1(nz_val1),
    .nz_val2(nz_val2),
    .nz_val3(nz_val3),
    .nz_col0(nz_col0),
    .nz_col1(nz_col1),
    .nz_col2(nz_col2),
    .nz_col3(nz_col3),
    .x_read_addr0(x_read_addr0),
    .x_read_addr1(x_read_addr1),
    .x_read_addr2(x_read_addr2),
    .x_read_addr3(x_read_addr3),
    .x_val0(x_val0),
    .x_val1(x_val1),
    .x_val2(x_val2),
    .x_val3(x_val3)
  );

  spmv_engine #(
    .P_ROW_COUNT(P_ROW_COUNT),
    .P_COL_COUNT(P_COL_COUNT),
    .P_ROW_PTR_COUNT(P_ROW_PTR_COUNT),
    .P_MAX_NNZ(P_MAX_NNZ),
    .P_LANES(P_LANES)
  ) u_spmv_engine (
    .clk(clk),
    .rst(rst),
    .start_fire(start_fire),
    .start_job_tag(job_tag),
    .row_ptr_read_addr0(row_ptr_read_addr0),
    .row_ptr_read_data0(row_ptr_read_data0),
    .nz_read_addr0(nz_read_addr0),
    .nz_read_addr1(nz_read_addr1),
    .nz_read_addr2(nz_read_addr2),
    .nz_read_addr3(nz_read_addr3),
    .nz_val0(nz_val0),
    .nz_val1(nz_val1),
    .nz_val2(nz_val2),
    .nz_val3(nz_val3),
    .nz_col0(nz_col0),
    .nz_col1(nz_col1),
    .nz_col2(nz_col2),
    .nz_col3(nz_col3),
    .x_read_addr0(x_read_addr0),
    .x_read_addr1(x_read_addr1),
    .x_read_addr2(x_read_addr2),
    .x_read_addr3(x_read_addr3),
    .x_val0(x_val0),
    .x_val1(x_val1),
    .x_val2(x_val2),
    .x_val3(x_val3),
    .busy(busy_i),
    .out_valid(out_valid),
    .out_ready(out_ready),
    .out_row(out_row),
    .out_value(out_value),
    .out_job_tag(out_job_tag)
  );

endmodule
