module product_stage_4x112 #(
    parameter int FILTER_COUNT = 4,
    parameter int LANE_COUNT   = 112
) (
    input  logic          clk,
    input  logic          rst,
    input  logic          s0_valid,
    input  logic [1791:0] s0_q_flat,
    input  logic [7167:0] s0_keys_flat,
    input  logic [15:0]   s0_tag,
    output logic          s1_valid,
    output logic [14335:0] s1_products,
    output logic [15:0]   s1_tag
);

    localparam int PRODUCT_COUNT = FILTER_COUNT * LANE_COUNT;

    always_ff @(posedge clk) begin
        for (int h = 0; h < FILTER_COUNT; h++) begin
            for (int i = 0; i < LANE_COUNT; i++) begin
                int p;
                p = (h * LANE_COUNT) + i;
                s1_products[(p*32) +: 32] <=
                    $signed(s0_q_flat[(i*16) +: 16]) *
                    $signed(s0_keys_flat[(p*16) +: 16]);
            end
        end
        s1_tag <= s0_tag;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            s1_valid <= 1'b0;
        end else begin
            s1_valid <= s0_valid;
        end
    end

endmodule
