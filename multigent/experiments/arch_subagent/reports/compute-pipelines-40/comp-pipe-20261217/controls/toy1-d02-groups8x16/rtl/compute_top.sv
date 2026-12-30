module compute_top #(
    parameter int GROUP_COUNT    = 8,
    parameter int LANES_PER_GROUP = 16,
    parameter int ELEM_W         = 16,
    parameter int TAG_W          = 12,
    parameter int SUM_W          = 48,
    parameter int OUT_FIFO_DEPTH = 16,
    parameter int CORE_LATENCY   = 6
) (
    input  logic                                   clk,
    input  logic                                   rst,
    input  logic [GROUP_COUNT-1:0]                 in_valid,
    output logic [GROUP_COUNT-1:0]                 in_ready,
    input  logic [GROUP_COUNT*LANES_PER_GROUP*ELEM_W-1:0] a_flat,
    input  logic [GROUP_COUNT*LANES_PER_GROUP*ELEM_W-1:0] b_flat,
    input  logic [GROUP_COUNT*TAG_W-1:0]           in_tags,
    output logic [GROUP_COUNT-1:0]                 out_valid,
    input  logic [GROUP_COUNT-1:0]                 out_ready,
    output logic [GROUP_COUNT*SUM_W-1:0]           out_sums,
    output logic [GROUP_COUNT*TAG_W-1:0]           out_tags
);

    genvar g;
    generate
        for (g = 0; g < GROUP_COUNT; g++) begin : gen_groups
            logic signed [SUM_W-1:0] sum_g;
            logic [TAG_W-1:0]        tag_g;

            group_engine #(
                .LANES_PER_GROUP(LANES_PER_GROUP),
                .ELEM_W(ELEM_W),
                .TAG_W(TAG_W),
                .SUM_W(SUM_W),
                .OUT_FIFO_DEPTH(OUT_FIFO_DEPTH),
                .CORE_LATENCY(CORE_LATENCY)
            ) u_group_engine (
                .clk      (clk),
                .rst      (rst),
                .in_valid_g(in_valid[g]),
                .in_ready_g(in_ready[g]),
                .a_g_flat (a_flat[(g*LANES_PER_GROUP*ELEM_W) +: (LANES_PER_GROUP*ELEM_W)]),
                .b_g_flat (b_flat[(g*LANES_PER_GROUP*ELEM_W) +: (LANES_PER_GROUP*ELEM_W)]),
                .tag_g_in (in_tags[(g*TAG_W) +: TAG_W]),
                .out_valid_g(out_valid[g]),
                .out_ready_g(out_ready[g]),
                .sum_g_out(sum_g),
                .tag_g_out(tag_g)
            );

            assign out_sums[(g*SUM_W) +: SUM_W] = sum_g;
            assign out_tags[(g*TAG_W) +: TAG_W] = tag_g;
        end
    endgenerate

endmodule
