// Register a synchronous-memory output and skew lane n by n additional
// cycles. A single valid delay supplies all lanes. The payload delays can
// infer shift-register LUTs since reset only invalidates their contents.
module cp_p3_ffn_wave_ingress #(
    parameter int LANES = 32,
    parameter int DATA_W = 16
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    in_valid,
    input  logic [LANES*DATA_W-1:0] in_words,
    output logic [LANES*DATA_W-1:0] out_words
);
    logic [LANES-1:0] valid_delay;

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_delay <= '0;
        end else begin
            valid_delay[0] <= in_valid;
            for (int step = 1; step < LANES; step++)
                valid_delay[step] <= valid_delay[step-1];
        end
    end

    for (genvar lane = 0; lane < LANES; lane++) begin : g_lane
        logic [DATA_W-1:0] data_delay [lane+1];
        always_ff @(posedge clk) begin
            data_delay[0] <= in_words[lane*DATA_W +: DATA_W];
            for (int step = 1; step <= lane; step++)
                data_delay[step] <= data_delay[step-1];
        end
        assign out_words[lane*DATA_W +: DATA_W] =
            valid_delay[lane] ? data_delay[lane] : '0;
    end
endmodule
