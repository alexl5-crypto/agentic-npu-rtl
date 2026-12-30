module rv_result_fifo #(
    parameter int VALUE_W = 16,
    parameter int INDEX_W = 8,
    parameter int TAG_W = 16,
    parameter int OUT_FIFO_DEPTH = 16
) (
    input  logic                      clk,
    input  logic                      rst,
    input  logic                      s_valid,
    output logic                      s_ready,
    input  logic signed [VALUE_W-1:0] s_max,
    input  logic [INDEX_W-1:0]       s_index,
    input  logic [TAG_W-1:0]         s_tag,
    output logic                      m_valid,
    input  logic                      m_ready,
    output logic signed [VALUE_W-1:0] m_max,
    output logic [INDEX_W-1:0]       m_index,
    output logic [TAG_W-1:0]         m_tag
);

    localparam int PTR_W = (OUT_FIFO_DEPTH <= 1) ? 1 : $clog2(OUT_FIFO_DEPTH);
    localparam int CNT_W = $clog2(OUT_FIFO_DEPTH + 1);

    logic signed [VALUE_W-1:0] mem_max   [0:OUT_FIFO_DEPTH-1];
    logic [INDEX_W-1:0]        mem_index [0:OUT_FIFO_DEPTH-1];
    logic [TAG_W-1:0]          mem_tag   [0:OUT_FIFO_DEPTH-1];

    logic [PTR_W-1:0] rd_ptr, wr_ptr;
    logic [CNT_W-1:0] count;
    logic             do_enq, do_deq;

    function automatic [PTR_W-1:0] ptr_inc(input logic [PTR_W-1:0] p);
        begin
            if (p == PTR_W'(OUT_FIFO_DEPTH - 1)) begin
                ptr_inc = '0;
            end else begin
                ptr_inc = p + PTR_W'(1);
            end
        end
    endfunction

    assign s_ready = (~rst) && (count < OUT_FIFO_DEPTH);
    assign m_valid = (~rst) && (count != 0);

    assign do_enq = s_valid && s_ready;
    assign do_deq = m_valid && m_ready;

    always_ff @(posedge clk) begin
        if (rst) begin
            rd_ptr <= '0;
            wr_ptr <= '0;
            count  <= '0;
        end else begin
            if (do_enq) begin
                mem_max[wr_ptr]   <= s_max;
                mem_index[wr_ptr] <= s_index;
                mem_tag[wr_ptr]   <= s_tag;
                wr_ptr            <= ptr_inc(wr_ptr);
            end

            if (do_deq) begin
                rd_ptr <= ptr_inc(rd_ptr);
            end

            case ({do_enq, do_deq})
                2'b10: count <= count + CNT_W'(1);
                2'b01: count <= count - CNT_W'(1);
                default: count <= count;
            endcase
        end
    end

    always_comb begin
        if (count != 0) begin
            m_max   = mem_max[rd_ptr];
            m_index = mem_index[rd_ptr];
            m_tag   = mem_tag[rd_ptr];
        end else begin
            m_max   = '0;
            m_index = '0;
            m_tag   = '0;
        end
    end

endmodule
