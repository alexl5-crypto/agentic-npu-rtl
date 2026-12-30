module systolic_pe_int16 (
    input  logic               clk,
    input  logic               rst,
    input  logic               acc_clear,
    input  logic               acc_en,
    input  logic signed [15:0] a_in,
    input  logic signed [15:0] b_in,
    output logic signed [15:0] a_out,
    output logic signed [15:0] b_out,
    output logic signed [47:0] acc_value
);

    logic signed [47:0] acc_reg;
    logic signed [31:0] prod32;
    logic signed [47:0] prod48;

    assign prod32    = a_in * b_in;
    assign prod48    = {{16{prod32[31]}}, prod32};
    assign acc_value = acc_reg;

    always_ff @(posedge clk) begin
        if (rst) begin
            a_out   <= '0;
            b_out   <= '0;
            acc_reg <= '0;
        end else begin
            a_out <= a_in;
            b_out <= b_in;

            if (acc_clear) begin
                acc_reg <= '0;
                a_out   <= '0;
                b_out   <= '0;
            end else if (acc_en) begin
                acc_reg <= acc_reg + prod48;
            end
        end
    end

endmodule
