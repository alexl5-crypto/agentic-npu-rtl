module gemm_pe (
    input  logic               clk,
    input  logic               rst,
    input  logic               en,
    input  logic               clr,
    input  logic signed [15:0] a_in,
    input  logic signed [15:0] b_in,
    output logic signed [15:0] a_out,
    output logic signed [15:0] b_out,
    output logic signed [47:0] acc_out
);

    logic signed [31:0] prod32;
    logic signed [47:0] prod48;

    assign prod32 = $signed(a_in) * $signed(b_in);
    assign prod48 = {{16{prod32[31]}}, prod32};

    always_ff @(posedge clk) begin
        if (rst) begin
            a_out   <= '0;
            b_out   <= '0;
            acc_out <= '0;
        end else begin
            // Forwarding path: unchanged behavior (advance only when enabled).
            if (en) begin
                a_out <= a_in;
                b_out <= b_in;
            end

            // Accumulator path: explicit mutually exclusive clear vs MAC update.
            if (clr) begin
                acc_out <= '0;
            end else if (en) begin
                acc_out <= acc_out + prod48;
            end
        end
    end

endmodule
