module gemv_operand_bank #(
    parameter int W = 128,
    parameter int D = 128,
    parameter int A = 8
) (
    input  logic         clk,
    input  logic         we,
    input  logic         re,
    input  logic [A-1:0] wa,
    input  logic [A-1:0] ra,
    input  logic [W-1:0] di,
    output logic [W-1:0] q
);
    (* ram_style = "block" *) logic [W-1:0] mem [0:D-1];

    always_ff @(posedge clk) begin
        if (we) mem[wa] <= di;
        if (re) q <= mem[ra];
    end
endmodule
