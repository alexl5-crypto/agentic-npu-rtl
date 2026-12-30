// A single synchronous read and write. The caller registers write data
// locally and completes the last write before issuing a compute read.
module cp_p4_hybrid_bank #(parameter int BLOCKS=128) (
    input logic clk,wr,rd,
    input logic [$clog2(BLOCKS)-1:0] write_addr,read_addr,
    input logic [127:0] data,
    output logic [127:0] word
);
    (* ram_style="block" *) logic [127:0] mem [0:BLOCKS-1];
    always_ff @(posedge clk) begin
        if (wr) mem[write_addr] <= data;
        if (rd) word <= mem[read_addr];
    end
endmodule
