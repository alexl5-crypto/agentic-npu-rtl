// One independent signed vector dot stream. Reserve storage at admission so
// output stalls never fan out into product or sum register clock enables.
// A result transfers after 4 + ceil(log2(LANES)) cycles with a ready sink,
// plus one per internal sum level when REGISTER_LINKS is enabled.
module cp_p2_dot_tree #(
    parameter int LANES = 16,
    parameter int ELEM_W = 16,
    parameter int TAG_W = 16,
    parameter int SUM_W = 48,
    parameter int DEPTH = 16,
    parameter bit REGISTER_LINKS = 1'b0
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         in_valid,
    output logic                         in_ready,
    input  logic [LANES*ELEM_W-1:0]       a_flat,
    input  logic [LANES*ELEM_W-1:0]       b_flat,
    input  logic [TAG_W-1:0]             in_tag,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic signed [SUM_W-1:0]      out_sum,
    output logic [TAG_W-1:0]             out_tag
);
    localparam int LEVELS = $clog2(LANES);
    localparam int PROD_W = 2 * ELEM_W;
    localparam int EXACT_W = PROD_W + LEVELS;
    localparam int LINKS = (REGISTER_LINKS && LEVELS > 0) ? LEVELS - 1 : 0;
    localparam int STAGES = 3 + LEVELS + LINKS;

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
                if (REGISTER_LINKS && l < LEVELS) begin : g_link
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

    logic [STAGES-1:0] valid;
    logic [TAG_W-1:0] tag [STAGES];
    always_ff @(posedge clk) begin
        if (rst) valid <= '0;
        else valid <= {valid[STAGES-2:0], in_valid && in_ready};
        tag[0] <= in_tag;
        for (int s = 1; s < STAGES; s++) tag[s] <= tag[s-1];
    end

    wire signed [EXACT_W-1:0] result = g_level[LEVELS].word[0];
    wire signed [SUM_W-1:0] extended = SUM_W'($signed(result));
    cp_credit_sink #(.DATA_W(TAG_W+SUM_W), .DEPTH(DEPTH)) u_return (
        .clk(clk), .rst(rst), .reserve_valid(in_valid), .reserve_ready(in_ready),
        .result_valid(valid[STAGES-1]), .result_data({tag[STAGES-1],extended}),
        .out_valid(out_valid), .out_ready(out_ready), .out_data({out_tag,out_sum})
    );

    if (LANES < 1 || ELEM_W < 1 || TAG_W < 1 || SUM_W < EXACT_W || DEPTH < STAGES+2) begin : g_bad
        initial $fatal(1, "Insufficient dot tree capacity or arithmetic precision");
    end
endmodule
