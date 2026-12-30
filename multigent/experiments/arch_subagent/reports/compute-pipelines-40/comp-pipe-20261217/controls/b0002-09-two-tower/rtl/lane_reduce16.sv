module lane_reduce16 #(
    parameter int REDUCE_PIPE_STAGES = 5
) (
    input  logic                   clk,
    input  logic                   rst,
    input  logic                   in_valid,
    input  logic signed [16*32-1:0] prod_lanes,
    output logic                   out_valid,
    output logic signed [39:0]     out_sum
);

    logic signed [39:0] sum_comb;

    logic signed [39:0] sum_pipe   [0:REDUCE_PIPE_STAGES-1];
    logic               valid_pipe [0:REDUCE_PIPE_STAGES-1];

    always_comb begin
        sum_comb = '0;
        for (int i = 0; i < 16; i++) begin
            sum_comb = sum_comb + $signed(prod_lanes[(i*32) +: 32]);
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            for (int s = 0; s < REDUCE_PIPE_STAGES; s++) begin
                sum_pipe[s]   <= '0;
                valid_pipe[s] <= 1'b0;
            end
        end else begin
            sum_pipe[0]   <= sum_comb;
            valid_pipe[0] <= in_valid;

            for (int s = 1; s < REDUCE_PIPE_STAGES; s++) begin
                sum_pipe[s]   <= sum_pipe[s-1];
                valid_pipe[s] <= valid_pipe[s-1];
            end
        end
    end

    assign out_sum   = sum_pipe[REDUCE_PIPE_STAGES-1];
    assign out_valid = valid_pipe[REDUCE_PIPE_STAGES-1];

endmodule
