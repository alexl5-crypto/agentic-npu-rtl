module rv_result_fifo #(
    parameter int ELEM_BITS = 16,
    parameter int INDEX_BITS = 8,
    parameter int TAG_BITS = 16,
    parameter int OUT_FIFO_DEPTH = 16
) (
    input  logic                        clk,
    input  logic                        rst,
    input  logic                        in_valid,
    output logic                        in_ready,
    input  logic signed [ELEM_BITS-1:0] in_max,
    input  logic [INDEX_BITS-1:0]       in_index,
    input  logic [TAG_BITS-1:0]         in_tag,
    output logic                        out_valid,
    input  logic                        out_ready,
    output logic signed [ELEM_BITS-1:0] out_max,
    output logic [INDEX_BITS-1:0]       out_index,
    output logic [TAG_BITS-1:0]         out_tag
);

    localparam int PTR_W   = (OUT_FIFO_DEPTH <= 1) ? 1 : $clog2(OUT_FIFO_DEPTH);
    localparam int COUNT_W = $clog2(OUT_FIFO_DEPTH + 1);

    logic signed [ELEM_BITS-1:0] mem_max   [0:OUT_FIFO_DEPTH-1];
    logic [INDEX_BITS-1:0]       mem_index [0:OUT_FIFO_DEPTH-1];
    logic [TAG_BITS-1:0]         mem_tag   [0:OUT_FIFO_DEPTH-1];

    logic [PTR_W-1:0] wr_ptr, rd_ptr;
    logic [COUNT_W-1:0] count;

    logic do_enq, do_deq;
    logic fifo_nonempty;

    function automatic logic [PTR_W-1:0] ptr_inc(input logic [PTR_W-1:0] p);
        begin
            if (p == PTR_W'(OUT_FIFO_DEPTH-1)) begin
                ptr_inc = '0;
            end else begin
                ptr_inc = p + 1'b1;
            end
        end
    endfunction

    assign in_ready     = (count < OUT_FIFO_DEPTH);
    assign fifo_nonempty = (count != 0);
    assign out_valid    = fifo_nonempty && !rst;

    assign out_max   = mem_max[rd_ptr];
    assign out_index = mem_index[rd_ptr];
    assign out_tag   = mem_tag[rd_ptr];

    always_ff @(posedge clk) begin
        if (rst) begin
            wr_ptr <= '0;
            rd_ptr <= '0;
            count  <= '0;
        end else begin
            do_enq = in_valid && in_ready;
            do_deq = fifo_nonempty && out_ready;

            case ({do_enq, do_deq})
                2'b10: begin
                    mem_max[wr_ptr]   <= in_max;
                    mem_index[wr_ptr] <= in_index;
                    mem_tag[wr_ptr]   <= in_tag;
                    wr_ptr            <= ptr_inc(wr_ptr);
                    count             <= count + 1'b1;
                end
                2'b01: begin
                    rd_ptr <= ptr_inc(rd_ptr);
                    count  <= count - 1'b1;
                end
                2'b11: begin
                    mem_max[wr_ptr]   <= in_max;
                    mem_index[wr_ptr] <= in_index;
                    mem_tag[wr_ptr]   <= in_tag;
                    wr_ptr            <= ptr_inc(wr_ptr);
                    rd_ptr            <= ptr_inc(rd_ptr);
                end
                default: begin
                end
            endcase
        end
    end

endmodule
