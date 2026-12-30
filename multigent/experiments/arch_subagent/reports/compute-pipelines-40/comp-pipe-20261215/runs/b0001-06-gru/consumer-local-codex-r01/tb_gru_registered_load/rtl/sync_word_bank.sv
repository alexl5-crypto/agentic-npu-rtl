module sync_word_bank #(
  parameter int WIDTH = 256,
  parameter int DEPTH = 32,
  parameter int ADDR_W = 5,
  parameter [8*11-1:0] RAM_STYLE = "block"
) (
  input  logic                 clk,
  input  logic                 we,
  input  logic [ADDR_W-1:0]    waddr,
  input  logic [WIDTH-1:0]     wdata,
  input  logic                 re,
  input  logic [ADDR_W-1:0]    raddr,
  output logic [WIDTH-1:0]     rdata
);

  logic [WIDTH-1:0] rdata_i;
  assign rdata = rdata_i;

  generate
    if (RAM_STYLE == "block") begin : g_mem_block
      (* ram_style = "block" *) logic [WIDTH-1:0] mem [0:DEPTH-1];
      always_ff @(posedge clk) begin
        if (we)
          mem[waddr] <= wdata;
        if (re)
          rdata_i <= mem[raddr];
      end
    end else if (RAM_STYLE == "distributed") begin : g_mem_distributed
      (* ram_style = "distributed" *) logic [WIDTH-1:0] mem [0:DEPTH-1];
      always_ff @(posedge clk) begin
        if (we)
          mem[waddr] <= wdata;
        if (re)
          rdata_i <= mem[raddr];
      end
    end else if (RAM_STYLE == "ultra") begin : g_mem_ultra
      (* ram_style = "ultra" *) logic [WIDTH-1:0] mem [0:DEPTH-1];
      always_ff @(posedge clk) begin
        if (we)
          mem[waddr] <= wdata;
        if (re)
          rdata_i <= mem[raddr];
      end
    end else if (RAM_STYLE == "auto") begin : g_mem_auto
      (* ram_style = "auto" *) logic [WIDTH-1:0] mem [0:DEPTH-1];
      always_ff @(posedge clk) begin
        if (we)
          mem[waddr] <= wdata;
        if (re)
          rdata_i <= mem[raddr];
      end
    end else begin : g_mem_default
      logic [WIDTH-1:0] mem [0:DEPTH-1];
      always_ff @(posedge clk) begin
        if (we)
          mem[waddr] <= wdata;
        if (re)
          rdata_i <= mem[raddr];
      end
    end
  endgenerate

endmodule
