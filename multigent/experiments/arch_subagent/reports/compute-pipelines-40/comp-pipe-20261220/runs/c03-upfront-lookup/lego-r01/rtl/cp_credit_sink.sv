// Accept a reservation before starting work in an unstalled pipeline. The
// producer forwards exactly one ordered result per reservation, after at least
// one rising edge. result_valid needs no ready because its slot is reserved.
module cp_credit_sink #(
    parameter int DATA_W = 32,
    parameter int DEPTH = 16
) (
    input  logic              clk,
    input  logic              rst,
    input  logic              reserve_valid,
    output logic              reserve_ready,
    input  logic              result_valid,
    input  logic [DATA_W-1:0] result_data,
    output logic              out_valid,
    input  logic              out_ready,
    output logic [DATA_W-1:0] out_data
);
    localparam int COUNT_W = $clog2(DEPTH + 1);
    localparam int ADDR_W  = DEPTH > 1 ? $clog2(DEPTH) : 1;

    logic [COUNT_W-1:0] outstanding;
    logic reserve, retire;

    always_ff @(posedge clk) begin
        if (rst)
            outstanding <= '0;
        else begin
            case ({reserve, retire})
                2'b10: outstanding <= outstanding + 1'b1;
                2'b01: outstanding <= outstanding - 1'b1;
                default: ;
            endcase
        end
    end

    assign reserve_ready = !rst && (outstanding < COUNT_W'(DEPTH));
    assign reserve = reserve_valid && reserve_ready;
    assign retire = out_valid && out_ready;

    // Keep a registered FIFO head to decouple the output port from tail RAM
    // indexing. Tail entries exist only while the head is occupied.
    logic head_valid;
    logic [DATA_W-1:0] head;
    logic [DATA_W-1:0] tail [DEPTH];
    logic [COUNT_W-1:0] tail_count;
    logic [ADDR_W-1:0] rd_ptr, wr_ptr;
    logic head_available, tail_pop, tail_push, direct_result;

    assign out_valid = !rst && head_valid;
    assign out_data = head;
    assign head_available = !head_valid || retire;
    assign tail_pop = head_available && (tail_count != 0);
    assign direct_result = result_valid && head_available && (tail_count == 0);
    assign tail_push = result_valid && !direct_result;

    always_ff @(posedge clk) begin
        if (rst) begin
            head_valid <= 1'b0;
            tail_count <= '0;
            rd_ptr <= '0;
            wr_ptr <= '0;
        end else begin
            if (head_available)
                head_valid <= tail_pop || direct_result;
            if (tail_pop)
                rd_ptr <= (rd_ptr == ADDR_W'(DEPTH - 1)) ? '0 : rd_ptr + 1'b1;
            if (tail_push)
                wr_ptr <= (wr_ptr == ADDR_W'(DEPTH - 1)) ? '0 : wr_ptr + 1'b1;
            case ({tail_push, tail_pop})
                2'b10: tail_count <= tail_count + 1'b1;
                2'b01: tail_count <= tail_count - 1'b1;
                default: ;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (tail_pop)
            head <= tail[rd_ptr];
        else if (direct_result)
            head <= result_data;
        if (tail_push)
            tail[wr_ptr] <= result_data;
    end

    if (DEPTH < 1 || DATA_W < 1) begin : g_invalid_parameters
        initial $fatal(1, "cp_credit_sink requires positive DEPTH and DATA_W");
    end
endmodule
