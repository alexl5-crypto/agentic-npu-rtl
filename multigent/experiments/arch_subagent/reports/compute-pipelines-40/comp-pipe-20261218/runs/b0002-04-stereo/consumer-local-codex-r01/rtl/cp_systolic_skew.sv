// Feed one side of a nearest-neighbor systolic array. Lane i is delayed by i
// clocks so that both operands at cell (row, col) carry the same K step.
module cp_systolic_skew #(
    parameter int LANES = 32,
    parameter int DATA_W = 16
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    in_valid,
    input  logic [LANES*DATA_W-1:0] in_data,
    output logic [LANES*DATA_W-1:0] out_data
);
    for (genvar i = 0; i < LANES; i++) begin : g_lane
        if (i == 0) begin : g_unskewed
            assign out_data[0 +: DATA_W] = (!rst && in_valid) ? in_data[0 +: DATA_W] : '0;
        end else begin : g_delayed
            logic [DATA_W-1:0] delay_data [i];
            logic [i-1:0] delay_valid;
            always_ff @(posedge clk) begin
                delay_data[0] <= in_data[i*DATA_W +: DATA_W];
                delay_valid[0] <= !rst && in_valid;
                for (int step = 1; step < i; step++) begin
                    delay_data[step] <= delay_data[step-1];
                    delay_valid[step] <= !rst && delay_valid[step-1];
                end
            end
            assign out_data[i*DATA_W +: DATA_W] =
                (!rst && delay_valid[i-1]) ? delay_data[i-1] : '0;
        end
    end
endmodule
