// Register one copy per group of consumers. Align other operands and tags by
// one cycle in the caller. In-flight work drains with its own valid token.
module cp_operand_broadcast #(
    parameter int WORD_W = 256,
    parameter int GROUPS = 8
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    in_valid,
    input  logic [WORD_W-1:0]        in_word,
    output logic [GROUPS-1:0]        group_valid,
    output logic [GROUPS*WORD_W-1:0] group_words
);
    for (genvar g = 0; g < GROUPS; g++) begin : receiver
        (* keep = "yes", equivalent_register_removal = "no" *)
        logic [WORD_W-1:0] word_q;
        (* equivalent_register_removal = "no" *)
        logic valid_q;

        always_ff @(posedge clk) begin
            word_q <= in_word;
            valid_q <= !rst && in_valid;
        end

        assign group_words[g*WORD_W +: WORD_W] = word_q;
        assign group_valid[g] = valid_q && !rst;
    end
endmodule
