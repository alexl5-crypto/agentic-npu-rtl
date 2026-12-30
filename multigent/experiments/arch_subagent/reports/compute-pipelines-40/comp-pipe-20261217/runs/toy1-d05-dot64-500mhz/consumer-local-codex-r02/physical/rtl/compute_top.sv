module compute_top (
    input  logic clk, rst, in_valid,
    output logic in_ready,
    input  logic [1023:0] a_flat, b_flat,
    input  logic [15:0] in_tag,
    output logic out_valid,
    input  logic out_ready,
    output logic signed [47:0] out_sum,
    output logic [15:0] out_tag
);
    cp_p2_dot_tree #(
        .LANES(64), .TAG_W(16), .SUM_W(48), .DEPTH(16), .REGISTER_LINKS(1)
    ) u_dot (.*);
endmodule
