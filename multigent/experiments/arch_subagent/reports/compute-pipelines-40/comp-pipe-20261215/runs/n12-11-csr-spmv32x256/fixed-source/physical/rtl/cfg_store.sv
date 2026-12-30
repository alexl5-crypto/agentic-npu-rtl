module cfg_store #(
  parameter int unsigned P_ROW_COUNT     = 32,
  parameter int unsigned P_COL_COUNT     = 256,
  parameter int unsigned P_ROW_PTR_COUNT = 33,
  parameter int unsigned P_MAX_NNZ       = 512,
  parameter int unsigned P_LANES         = 4
) (
  input  logic              clk,
  input  logic              rst,
  input  logic              load_fire,
  input  logic [1:0]        load_kind,
  input  logic [8:0]        load_addr,
  input  logic [31:0]       load_data,
  input  logic [5:0]        row_ptr_read_addr0,
  output logic [9:0]        row_ptr_read_data0,
  input  logic [8:0]        nz_read_addr0,
  input  logic [8:0]        nz_read_addr1,
  input  logic [8:0]        nz_read_addr2,
  input  logic [8:0]        nz_read_addr3,
  output logic signed [15:0] nz_val0,
  output logic signed [15:0] nz_val1,
  output logic signed [15:0] nz_val2,
  output logic signed [15:0] nz_val3,
  output logic [7:0]        nz_col0,
  output logic [7:0]        nz_col1,
  output logic [7:0]        nz_col2,
  output logic [7:0]        nz_col3,
  input  logic [7:0]         x_read_addr0,
  input  logic [7:0]         x_read_addr1,
  input  logic [7:0]         x_read_addr2,
  input  logic [7:0]         x_read_addr3,
  output logic signed [15:0] x_val0,
  output logic signed [15:0] x_val1,
  output logic signed [15:0] x_val2,
  output logic signed [15:0] x_val3
);

  localparam int unsigned NZ_ADDR_W   = (P_MAX_NNZ <= 1) ? 1 : $clog2(P_MAX_NNZ);
  localparam int unsigned BANKS       = 4;
  localparam int unsigned BANK_DEPTH  = P_MAX_NNZ / BANKS;
  localparam int unsigned BANK_ADDR_W = (BANK_DEPTH <= 1) ? 1 : $clog2(BANK_DEPTH);

  logic signed [15:0] x_mem0 [0:P_COL_COUNT-1];
  logic signed [15:0] x_mem1 [0:P_COL_COUNT-1];
  logic signed [15:0] x_mem2 [0:P_COL_COUNT-1];
  logic signed [15:0] x_mem3 [0:P_COL_COUNT-1];

  logic [9:0] row_ptr_mem [0:P_ROW_PTR_COUNT-1];

  logic signed [15:0] nz_val_bank0 [0:BANK_DEPTH-1];
  logic signed [15:0] nz_val_bank1 [0:BANK_DEPTH-1];
  logic signed [15:0] nz_val_bank2 [0:BANK_DEPTH-1];
  logic signed [15:0] nz_val_bank3 [0:BANK_DEPTH-1];

  logic [7:0] nz_col_bank0 [0:BANK_DEPTH-1];
  logic [7:0] nz_col_bank1 [0:BANK_DEPTH-1];
  logic [7:0] nz_col_bank2 [0:BANK_DEPTH-1];
  logic [7:0] nz_col_bank3 [0:BANK_DEPTH-1];

  logic [1:0] wr_bank;
  logic [BANK_ADDR_W-1:0] wr_idx;

  assign wr_bank = load_addr[1:0];
  assign wr_idx  = load_addr[NZ_ADDR_W-1:2];

  always_ff @(posedge clk) begin
    if (load_fire) begin
      unique case (load_kind)
        2'b00: begin
          if (load_addr < P_COL_COUNT) begin
            x_mem0[load_addr[7:0]] <= $signed(load_data[15:0]);
            x_mem1[load_addr[7:0]] <= $signed(load_data[15:0]);
            x_mem2[load_addr[7:0]] <= $signed(load_data[15:0]);
            x_mem3[load_addr[7:0]] <= $signed(load_data[15:0]);
          end
        end
        2'b01: begin
          if (load_addr < P_ROW_PTR_COUNT) begin
            row_ptr_mem[load_addr[5:0]] <= load_data[9:0];
          end
        end
        2'b10: begin
          if (load_addr < P_MAX_NNZ) begin
            unique case (wr_bank)
              2'd0: begin
                nz_val_bank0[wr_idx] <= $signed(load_data[15:0]);
                nz_col_bank0[wr_idx] <= load_data[23:16];
              end
              2'd1: begin
                nz_val_bank1[wr_idx] <= $signed(load_data[15:0]);
                nz_col_bank1[wr_idx] <= load_data[23:16];
              end
              2'd2: begin
                nz_val_bank2[wr_idx] <= $signed(load_data[15:0]);
                nz_col_bank2[wr_idx] <= load_data[23:16];
              end
              default: begin
                nz_val_bank3[wr_idx] <= $signed(load_data[15:0]);
                nz_col_bank3[wr_idx] <= load_data[23:16];
              end
            endcase
          end
        end
        default: begin
          // kind=3: accepted no-write event
        end
      endcase
    end
  end

  always_comb begin
    if (row_ptr_read_addr0 < P_ROW_PTR_COUNT)
      row_ptr_read_data0 = row_ptr_mem[row_ptr_read_addr0];
    else
      row_ptr_read_data0 = 10'd0;
  end

  function automatic signed [15:0] fn_nz_val(input logic [8:0] addr);
    logic [1:0] b;
    logic [BANK_ADDR_W-1:0] i;
    begin
      b = addr[1:0];
      i = addr[NZ_ADDR_W-1:2];
      unique case (b)
        2'd0: fn_nz_val = nz_val_bank0[i];
        2'd1: fn_nz_val = nz_val_bank1[i];
        2'd2: fn_nz_val = nz_val_bank2[i];
        default: fn_nz_val = nz_val_bank3[i];
      endcase
    end
  endfunction

  function automatic [7:0] fn_nz_col(input logic [8:0] addr);
    logic [1:0] b;
    logic [BANK_ADDR_W-1:0] i;
    begin
      b = addr[1:0];
      i = addr[NZ_ADDR_W-1:2];
      unique case (b)
        2'd0: fn_nz_col = nz_col_bank0[i];
        2'd1: fn_nz_col = nz_col_bank1[i];
        2'd2: fn_nz_col = nz_col_bank2[i];
        default: fn_nz_col = nz_col_bank3[i];
      endcase
    end
  endfunction

  always_comb begin
    nz_val0 = fn_nz_val(nz_read_addr0);
    nz_val1 = fn_nz_val(nz_read_addr1);
    nz_val2 = fn_nz_val(nz_read_addr2);
    nz_val3 = fn_nz_val(nz_read_addr3);

    nz_col0 = fn_nz_col(nz_read_addr0);
    nz_col1 = fn_nz_col(nz_read_addr1);
    nz_col2 = fn_nz_col(nz_read_addr2);
    nz_col3 = fn_nz_col(nz_read_addr3);

    x_val0 = x_mem0[x_read_addr0];
    x_val1 = x_mem1[x_read_addr1];
    x_val2 = x_mem2[x_read_addr2];
    x_val3 = x_mem3[x_read_addr3];
  end

endmodule
