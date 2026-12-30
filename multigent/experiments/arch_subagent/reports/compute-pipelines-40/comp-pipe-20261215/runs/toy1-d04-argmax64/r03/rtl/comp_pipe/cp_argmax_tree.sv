// Signed maximum and smallest winning index. One compare/select per clocked
// level. A trailing odd item takes the same register boundary as a pair.
module cp_argmax_tree #(
    parameter int LANES = 64,
    parameter int ELEM_BITS = 16,
    parameter int TAG_BITS = 16,
    parameter int INDEX_BITS = (LANES > 1 ? $clog2(LANES) : 1),
    parameter int OUT_FIFO_DEPTH = 16,
    parameter bit USE_CREDITS = 1'b1
) (
    input  logic                            clk,
    input  logic                            rst,
    input  logic                            in_valid,
    output logic                            in_ready,
    input  logic [LANES*ELEM_BITS-1:0]       values_flat,
    input  logic [TAG_BITS-1:0]             in_tag,
    output logic                            out_valid,
    input  logic                            out_ready,
    output logic signed [ELEM_BITS-1:0]     out_max,
    output logic [INDEX_BITS-1:0]           out_index,
    output logic [TAG_BITS-1:0]             out_tag
);
    localparam int LEVELS = $clog2(LANES);
    localparam int ITEM_W = INDEX_BITS + ELEM_BITS;
    localparam int RESULT_W = TAG_BITS + ITEM_W;

    logic [LEVELS:0] level_valid;
    logic [RESULT_W-1:0] result;

    for (genvar l = 0; l <= LEVELS; l++) begin : g_level
        localparam int NUM_ITEMS = ((LANES - 1) >> l) + 1;
        localparam int LEVEL_W = TAG_BITS + ITEM_W * NUM_ITEMS;
        logic [LEVEL_W-1:0] next_payload, payload;
        logic next_valid;

        if (l == 0) begin : g_capture
            assign next_payload[LEVEL_W-1 -: TAG_BITS] = in_tag;
            assign next_valid = USE_CREDITS ? (in_valid && in_ready) : in_valid;
            for (genvar i = 0; i < LANES; i++) begin : g_input
                assign next_payload[i*ITEM_W +: ITEM_W] =
                    {INDEX_BITS'(i), values_flat[i*ELEM_BITS +: ELEM_BITS]};
            end
        end else begin : g_compare
            localparam int PREV_ITEMS = ((LANES - 1) >> (l - 1)) + 1;
            localparam int PREV_W = TAG_BITS + ITEM_W * PREV_ITEMS;
            assign next_payload[LEVEL_W-1 -: TAG_BITS] =
                g_level[l-1].payload[PREV_W-1 -: TAG_BITS];
            assign next_valid = level_valid[l-1];

            for (genvar i = 0; i < NUM_ITEMS; i++) begin : g_pair
                wire [ITEM_W-1:0] left = g_level[l-1].payload[(2*i)*ITEM_W +: ITEM_W];
                if (2*i+1 < PREV_ITEMS) begin : g_both
                    wire [ITEM_W-1:0] right = g_level[l-1].payload[(2*i+1)*ITEM_W +: ITEM_W];
                    // Earlier lanes always reach the left child.
                    wire left_wins = $signed(left[ELEM_BITS-1:0]) >= $signed(right[ELEM_BITS-1:0]);
                    assign next_payload[i*ITEM_W +: ITEM_W] = left_wins ? left : right;
                end else begin : g_tail
                    assign next_payload[i*ITEM_W +: ITEM_W] = left;
                end
            end
        end

        if (USE_CREDITS) begin : g_reserved
            always_ff @(posedge clk) begin
                payload <= next_payload;
                level_valid[l] <= !rst && next_valid;
            end
        end else begin : g_elastic
            wire stage_ready;
            wire downstream_ready;
            if (l == LEVELS) begin : g_last
                assign downstream_ready = out_ready;
            end else begin : g_inner
                assign downstream_ready = g_level[l+1].g_elastic.stage_ready;
            end
            cp_elastic_stage #(.DATA_W(LEVEL_W)) u_stage (
                .clk(clk), .rst(rst), .in_valid(next_valid), .in_ready(stage_ready),
                .in_data(next_payload), .out_valid(level_valid[l]),
                .out_ready(downstream_ready), .out_data(payload)
            );
        end
    end

    if (USE_CREDITS) begin : g_sink
        cp_credit_sink #(.DATA_W(RESULT_W), .DEPTH(OUT_FIFO_DEPTH)) u_sink (
            .clk(clk), .rst(rst), .reserve_valid(in_valid), .reserve_ready(in_ready),
            .result_valid(level_valid[LEVELS]), .result_data(g_level[LEVELS].payload),
            .out_valid(out_valid), .out_ready(out_ready), .out_data(result)
        );
    end else begin : g_direct
        assign in_ready = g_level[0].g_elastic.stage_ready;
        assign out_valid = level_valid[LEVELS];
        assign result = g_level[LEVELS].payload;
    end

    assign {out_tag, out_index, out_max} = result;

    if (LANES < 1 || ELEM_BITS < 1 || TAG_BITS < 1 || INDEX_BITS < 1 ||
        INDEX_BITS < LEVELS) begin : g_invalid_parameters
        initial $fatal(1, "cp_argmax_tree requires positive dimensions and sufficient index width");
    end
endmodule
