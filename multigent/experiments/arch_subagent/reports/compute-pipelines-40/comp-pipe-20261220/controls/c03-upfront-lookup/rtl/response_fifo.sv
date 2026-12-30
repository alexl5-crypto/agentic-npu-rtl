module response_fifo #(
    parameter int WORD_WIDTH = 128,
    parameter int TAG_WIDTH = 16,
    parameter int MAX_OUTSTANDING = 16
) (
    input  logic                  clk,
    input  logic                  rst,
    input  logic                  push_valid,
    output logic                  push_ready,
    input  logic [WORD_WIDTH-1:0] push_word,
    input  logic [TAG_WIDTH-1:0]  push_tag,
    input  logic                  pop_ready,
    output logic                  pop_valid,
    output logic [WORD_WIDTH-1:0] pop_word,
    output logic [TAG_WIDTH-1:0]  pop_tag,
    output logic [$clog2(MAX_OUTSTANDING+1)-1:0] count
);

    localparam int PTR_W = (MAX_OUTSTANDING <= 1) ? 1 : $clog2(MAX_OUTSTANDING);

    logic [WORD_WIDTH-1:0] mem_word [0:MAX_OUTSTANDING-1];
    logic [TAG_WIDTH-1:0]  mem_tag  [0:MAX_OUTSTANDING-1];
    logic [PTR_W-1:0]      wr_ptr;
    logic [PTR_W-1:0]      rd_ptr;

    logic do_push;
    logic do_pop;

    assign pop_valid = (count != '0);
    assign pop_word  = mem_word[rd_ptr];
    assign pop_tag   = mem_tag[rd_ptr];

    assign push_ready = (count < MAX_OUTSTANDING) || (pop_valid && pop_ready);

    assign do_push = push_valid && push_ready;
    assign do_pop  = pop_valid && pop_ready;

    always_ff @(posedge clk) begin
        if (rst) begin
            wr_ptr <= '0;
            rd_ptr <= '0;
            count  <= '0;
        end else begin
            if (do_push) begin
                mem_word[wr_ptr] <= push_word;
                mem_tag[wr_ptr]  <= push_tag;
                if (wr_ptr == MAX_OUTSTANDING-1) begin
                    wr_ptr <= '0;
                end else begin
                    wr_ptr <= wr_ptr + {{(PTR_W-1){1'b0}},1'b1};
                end
            end

            if (do_pop) begin
                if (rd_ptr == MAX_OUTSTANDING-1) begin
                    rd_ptr <= '0;
                end else begin
                    rd_ptr <= rd_ptr + {{(PTR_W-1){1'b0}},1'b1};
                end
            end

            case ({do_push, do_pop})
                2'b10: count <= count + {{($clog2(MAX_OUTSTANDING+1)-1){1'b0}},1'b1};
                2'b01: count <= count - {{($clog2(MAX_OUTSTANDING+1)-1){1'b0}},1'b1};
                default: count <= count;
            endcase
        end
    end

endmodule
