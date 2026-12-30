// A free-running exact 16-product pipeline. The caller delays each word's
// valid token by five clocks and commits to a separate signed accumulator.
module cp_p2_gru_dot16 (
    input  logic clk,
    input  logic [255:0] vector_word, weight_word,
    output logic signed [35:0] partial
);
    (* use_dsp = "yes" *) logic signed [31:0] products [16];
    (* use_dsp = "no" *) logic signed [32:0] pairs [8];
    (* use_dsp = "no" *) logic signed [33:0] quads [4];
    (* use_dsp = "no" *) logic signed [34:0] halves [2];
    (* use_dsp = "no" *) logic signed [35:0] total;

    for (genvar p=0; p<16; p++) begin : g_products
        always_ff @(posedge clk)
            products[p] <= $signed(vector_word[p*16 +: 16]) * $signed(weight_word[p*16 +: 16]);
    end
    for (genvar n=0; n<8; n++) begin : g_pairs
        always_ff @(posedge clk)
            pairs[n] <= 33'($signed(products[2*n])) + 33'($signed(products[2*n+1]));
    end
    for (genvar n=0; n<4; n++) begin : g_quads
        always_ff @(posedge clk)
            quads[n] <= 34'($signed(pairs[2*n])) + 34'($signed(pairs[2*n+1]));
    end
    for (genvar n=0; n<2; n++) begin : g_halves
        always_ff @(posedge clk)
            halves[n] <= 35'($signed(quads[2*n])) + 35'($signed(quads[2*n+1]));
    end
    always_ff @(posedge clk)
        total <= 36'($signed(halves[0])) + 36'($signed(halves[1]));
    assign partial = total;
endmodule
