// Registered input, DSP product, product output and exact balanced add tree.
// Caller supplies admission and keeps metadata aligned for 3+clog2(LANES)+LINKS edges.
module cp_p4_dot_core #(
    parameter int LANES=96, LINKS=6, ELEM_W=16
) (
    input logic clk,
    input logic [LANES*ELEM_W-1:0] a_flat,b_flat,
    output logic signed [47:0] result
);
    localparam int LEVELS=$clog2(LANES), PROD_W=2*ELEM_W;
    if (LANES<1 || LINKS<0 || LINKS>LEVELS || PROD_W+LEVELS>48)
        initial $fatal(1,"dot tree shape");
    // Clock every data register, even on bubbles. Only valid bits and sink
    // ownership are reset. Each level holds one exact sum over adjacent lanes.
    for (genvar l = 0; l <= LEVELS; l++) begin : g_level
        localparam int ITEMS = ((LANES - 1) >> l) + 1;
        localparam int W = PROD_W + l;
        logic signed [W-1:0] word [ITEMS];
        for (genvar i = 0; i < ITEMS; i++) begin : g_lane
            if (l == 0) begin : g_dsp
                logic signed [ELEM_W-1:0] a, b;
                (* use_dsp = "yes" *) logic signed [PROD_W-1:0] product;
                always_ff @(posedge clk) begin
                    a <= $signed(a_flat[i*ELEM_W +: ELEM_W]);
                    b <= $signed(b_flat[i*ELEM_W +: ELEM_W]);
                    product <= a * b;
                    word[i] <= product;
                end
            end else begin : g_pair
                localparam int PREV = ((LANES-1) >> (l-1)) + 1;
                wire signed [W-2:0] left = g_level[l-1].word[2*i];
                wire signed [W-2:0] right;
                if (2*i+1 < PREV) begin : g_right
                    assign right = g_level[l-1].word[2*i+1];
                end else begin : g_odd
                    assign right = '0;
                end
                wire signed [W-1:0] combined =
                    $signed({left[W-2],left}) + $signed({right[W-2],right});
                if (l <= LINKS) begin : g_link
                    logic signed [W-1:0] sum;
                    always_ff @(posedge clk) begin
                        sum <= combined;
                        word[i] <= sum;
                    end
                end else begin : g_single
                    always_ff @(posedge clk) word[i] <= combined;
                end
            end
        end
    end


    assign result=48'($signed(g_level[LEVELS].word[0]));
endmodule
