module systolic_int16_pe (
    input  logic               clk,
    input  logic               rst_ctrl,
    input  logic               en,
    input  logic               clear_acc,
    input  logic signed [15:0] a_in,
    input  logic signed [15:0] b_in,
    output logic signed [15:0] a_out,
    output logic signed [15:0] b_out,
    output logic signed [47:0] acc_out
);

    logic signed [31:0] prod32;
    logic signed [47:0] prod48;

    assign prod32 = a_in * b_in;
    assign prod48 = {{16{prod32[31]}}, prod32};

    always_ff @(posedge clk) begin
        if (rst_ctrl) begin
            a_out   <= '0;
            b_out   <= '0;
            acc_out <= '0;
        end else if (en) begin
            a_out <= a_in;
            b_out <= b_in;
            if (clear_acc) acc_out <= '0;
            else           acc_out <= acc_out + prod48;
        end
    end

endmodule
