// Independent address/control per physical stripe, one atomic transaction.
// No stripe makes a data-dependent ready decision. All see the same reset,
// reservation, commit and retire events, so stripe 0 is representative.
module cp_striped_credit_sink #(
    parameter int DATA_W = 1622,
    parameter int DEPTH = 8,
    parameter int STRIPE_W = 128
) (
    input logic clk, rst, reserve_valid,
    output logic reserve_ready,
    input logic result_valid,
    input logic [DATA_W-1:0] result_data,
    output logic out_valid,
    input logic out_ready,
    output logic [DATA_W-1:0] out_data
);
    localparam int STRIPES = (DATA_W + STRIPE_W - 1) / STRIPE_W;
    wire [STRIPES-1:0] space, valid;
    assign reserve_ready = space[0];
    assign out_valid = valid[0];
    for (genvar i=0; i<STRIPES; i++) begin : shard
        localparam int LO = i*STRIPE_W;
        localparam int W = DATA_W-LO < STRIPE_W ? DATA_W-LO : STRIPE_W;
        (* keep_hierarchy = "yes" *) cp_credit_sink #(.DATA_W(W),.DEPTH(DEPTH)) fifo (
            .clk,.rst,.reserve_valid,.reserve_ready(space[i]),
            .result_valid,.result_data(result_data[LO+:W]),
            .out_valid(valid[i]),.out_ready,.out_data(out_data[LO+:W]));
    end
endmodule
