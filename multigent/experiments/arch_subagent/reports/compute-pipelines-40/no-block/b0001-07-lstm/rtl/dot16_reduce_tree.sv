module dot16_reduce_tree #(
    parameter int LANES = 16
) (
    input  logic                         clk,
    input  logic                         en,
    input  logic signed [LANES*32-1:0]   din,
    output logic signed [47:0]           dout,
    output logic                         dout_valid
);

    logic signed [31:0] lane [0:LANES-1];
    genvar i;
    generate
        for (i = 0; i < LANES; i++) begin : g_unpack
            assign lane[i] = din[32*i +: 32];
        end
    endgenerate

    logic signed [47:0] sum_comb;

    logic signed [32:0] l1 [0:7];
    logic signed [33:0] l2 [0:3];
    logic signed [34:0] l3 [0:1];
    logic signed [35:0] l4;

    integer j;
    always_comb begin
        if (LANES == 16) begin
            l1[0] = $signed(lane[0])  + $signed(lane[1]);
            l1[1] = $signed(lane[2])  + $signed(lane[3]);
            l1[2] = $signed(lane[4])  + $signed(lane[5]);
            l1[3] = $signed(lane[6])  + $signed(lane[7]);
            l1[4] = $signed(lane[8])  + $signed(lane[9]);
            l1[5] = $signed(lane[10]) + $signed(lane[11]);
            l1[6] = $signed(lane[12]) + $signed(lane[13]);
            l1[7] = $signed(lane[14]) + $signed(lane[15]);

            l2[0] = $signed(l1[0]) + $signed(l1[1]);
            l2[1] = $signed(l1[2]) + $signed(l1[3]);
            l2[2] = $signed(l1[4]) + $signed(l1[5]);
            l2[3] = $signed(l1[6]) + $signed(l1[7]);

            l3[0] = $signed(l2[0]) + $signed(l2[1]);
            l3[1] = $signed(l2[2]) + $signed(l2[3]);

            l4 = $signed(l3[0]) + $signed(l3[1]);

            sum_comb = {{12{l4[35]}}, l4};
        end else begin
            sum_comb = '0;
            for (j = 0; j < LANES; j++) begin
                sum_comb = sum_comb + $signed({{16{lane[j][31]}}, lane[j]});
            end
        end
    end

    always_ff @(posedge clk) begin
        dout_valid <= en;
        if (en) begin
            dout <= sum_comb;
        end
    end

endmodule
