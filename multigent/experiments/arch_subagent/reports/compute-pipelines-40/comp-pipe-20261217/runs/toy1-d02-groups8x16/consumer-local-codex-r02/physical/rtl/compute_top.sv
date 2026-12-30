module compute_top (
    input  logic clk, rst,
    input  logic [7:0] in_valid,
    output logic [7:0] in_ready,
    input  logic [2047:0] a_flat, b_flat,
    input  logic [95:0] in_tags,
    output logic [7:0] out_valid,
    input  logic [7:0] out_ready,
    output logic [383:0] out_sums,
    output logic [95:0] out_tags
);
    for (genvar g = 0; g < 8; g++) begin : g_row
        cp_p2_dot_tree #(.LANES(16), .TAG_W(12), .SUM_W(48), .DEPTH(16)) u_dot (
            .clk(clk), .rst(rst),
            .in_valid(in_valid[g]), .in_ready(in_ready[g]),
            .a_flat(a_flat[g*256 +: 256]), .b_flat(b_flat[g*256 +: 256]),
            .in_tag(in_tags[g*12 +: 12]),
            .out_valid(out_valid[g]), .out_ready(out_ready[g]),
            .out_sum(out_sums[g*48 +: 48]), .out_tag(out_tags[g*12 +: 12])
        );
    end
endmodule
