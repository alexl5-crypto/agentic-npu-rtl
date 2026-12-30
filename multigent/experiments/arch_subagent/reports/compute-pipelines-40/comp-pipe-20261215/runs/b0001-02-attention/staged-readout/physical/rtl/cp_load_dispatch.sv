// Address, bank, write mask and data travel in the opaque command. The caller
// sequences compute start after the selected engine's final pending write.
module cp_load_dispatch #(
    parameter int CMD_W = 544,
    parameter int DESTS = 4,
    parameter int DEST_W = (DESTS > 1) ? $clog2(DESTS) : 1
) (
    input  logic                   clk,
    input  logic                   rst,
    input  logic                   in_valid,
    output logic                   in_ready,
    input  logic [DEST_W-1:0]      in_dest,
    input  logic [CMD_W-1:0]       in_cmd,
    output logic [DESTS-1:0]       out_valid,
    input  logic [DESTS-1:0]       out_ready,
    output logic [DESTS*CMD_W-1:0] out_cmd
);
    logic [DESTS-1:0] selected, queue_ready;
    for (genvar g = 0; g < DESTS; g++) begin : local_queue
        assign selected[g] = in_dest == DEST_W'(g);
        cp_elastic_stage #(.DATA_W(CMD_W)) u_queue (
            .clk(clk), .rst(rst), .in_valid(in_valid && selected[g]),
            .in_ready(queue_ready[g]), .in_data(in_cmd),
            .out_valid(out_valid[g]), .out_ready(out_ready[g]),
            .out_data(out_cmd[g*CMD_W +: CMD_W])
        );
    end
    assign in_ready = !rst && |(selected & queue_ready);
endmodule
