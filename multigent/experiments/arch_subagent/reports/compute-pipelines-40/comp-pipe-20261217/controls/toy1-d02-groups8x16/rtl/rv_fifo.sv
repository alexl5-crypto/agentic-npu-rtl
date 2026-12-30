module rv_fifo #(
    parameter int SUM_W          = 48,
    parameter int TAG_W          = 12,
    parameter int OUT_FIFO_DEPTH = 16
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    in_valid,
    output logic                    in_ready,
    input  logic [SUM_W+TAG_W-1:0]  in_data,
    output logic                    out_valid,
    input  logic                    out_ready,
    output logic [SUM_W+TAG_W-1:0]  out_data
);

    localparam int DATA_W = SUM_W + TAG_W;
    localparam int PTR_W  = $clog2(OUT_FIFO_DEPTH);
    localparam int CNT_W  = $clog2(OUT_FIFO_DEPTH + 1);

    logic [DATA_W-1:0] mem [0:OUT_FIFO_DEPTH-1];
    logic [PTR_W-1:0]  wr_ptr;
    logic [PTR_W-1:0]  rd_ptr;
    logic [CNT_W-1:0]  count;

    logic do_enq, do_deq;

    assign out_valid = (count != 0);
    assign out_data  = mem[rd_ptr];

    assign in_ready = (count < OUT_FIFO_DEPTH) || (out_valid && out_ready && !rst);

    assign do_enq = in_valid && in_ready && !rst;
    assign do_deq = out_valid && out_ready && !rst;

    always_ff @(posedge clk) begin
        if (rst) begin
            wr_ptr <= '0;
            rd_ptr <= '0;
            count  <= '0;
        end else begin
            if (do_enq) begin
                mem[wr_ptr] <= in_data;
                if (wr_ptr == OUT_FIFO_DEPTH-1)
                    wr_ptr <= '0;
                else
                    wr_ptr <= wr_ptr + 1'b1;
            end

            if (do_deq) begin
                if (rd_ptr == OUT_FIFO_DEPTH-1)
                    rd_ptr <= '0;
                else
                    rd_ptr <= rd_ptr + 1'b1;
            end

            case ({do_enq, do_deq})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end

endmodule
