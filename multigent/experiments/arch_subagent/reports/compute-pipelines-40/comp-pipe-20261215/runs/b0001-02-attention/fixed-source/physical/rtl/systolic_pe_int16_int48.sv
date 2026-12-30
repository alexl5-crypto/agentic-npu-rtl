module systolic_pe_int16_int48 #(
    parameter int OPERAND_W       = 16,
    parameter int ACCUM_W         = 48,
    parameter int MAC_PIPE_STAGES = 1
) (
    input  logic                          clk,
    input  logic                          rst,
    input  logic                          clear,
    input  logic                          step_valid,
    input  logic signed [OPERAND_W-1:0]   a_in,
    input  logic signed [OPERAND_W-1:0]   b_in,
    output logic signed [OPERAND_W-1:0]   a_out,
    output logic signed [OPERAND_W-1:0]   b_out,
    output logic signed [ACCUM_W-1:0]     accum_out
);

    localparam int PIPE_REGS = (MAC_PIPE_STAGES > 1) ? (MAC_PIPE_STAGES - 1) : 1;

    logic signed [31:0] prod_pipe [0:PIPE_REGS-1];
    logic               vld_pipe  [0:PIPE_REGS-1];
    logic               clr_pipe  [0:PIPE_REGS-1];

    integer p;
    logic signed [31:0] prod_now;

    always_ff @(posedge clk) begin
        if (rst) begin
            a_out <= '0;
            b_out <= '0;
            for (p = 0; p < PIPE_REGS; p = p + 1) begin
                prod_pipe[p] <= '0;
                vld_pipe[p]  <= 1'b0;
                clr_pipe[p]  <= 1'b0;
            end
        end else begin
            if (step_valid) begin
                a_out <= a_in;
                b_out <= b_in;
            end

            if (MAC_PIPE_STAGES > 1) begin
                prod_pipe[0] <= a_in * b_in;
                vld_pipe[0]  <= step_valid;
                clr_pipe[0]  <= clear;
                for (p = 1; p < MAC_PIPE_STAGES-1; p = p + 1) begin
                    prod_pipe[p] <= prod_pipe[p-1];
                    vld_pipe[p]  <= vld_pipe[p-1];
                    clr_pipe[p]  <= clr_pipe[p-1];
                end
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            accum_out <= '0;
        end else begin
            if (MAC_PIPE_STAGES == 1) begin
                prod_now = a_in * b_in;
                if (step_valid) begin
                    if (clear)
                        accum_out <= {{(ACCUM_W-32){prod_now[31]}}, prod_now};
                    else
                        accum_out <= accum_out + {{(ACCUM_W-32){prod_now[31]}}, prod_now};
                end
            end else begin
                if (vld_pipe[MAC_PIPE_STAGES-2]) begin
                    if (clr_pipe[MAC_PIPE_STAGES-2])
                        accum_out <= {{(ACCUM_W-32){prod_pipe[MAC_PIPE_STAGES-2][31]}}, prod_pipe[MAC_PIPE_STAGES-2]};
                    else
                        accum_out <= accum_out + {{(ACCUM_W-32){prod_pipe[MAC_PIPE_STAGES-2][31]}}, prod_pipe[MAC_PIPE_STAGES-2]};
                end
            end
        end
    end

endmodule
