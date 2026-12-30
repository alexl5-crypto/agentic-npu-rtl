// A read samples one live word on the edge with in_valid. Leaf registers
// collect fixed local slices of the producer grid; each later level selects
// among at most four registered children. The caller reserves output capacity
// before issue because the pipeline advances every cycle.
module cp_indexed_readout #(
    parameter int ROWS = 32,
    parameter int COLS = 48,
    parameter int WORD_W = 48,
    parameter int TILE_ROWS = 4,
    parameter int TILE_COLS = 4,
    parameter int ROW_W = (ROWS > 1 ? $clog2(ROWS) : 1),
    parameter int COL_W = (COLS > 1 ? $clog2(COLS) : 1)
) (
    input  logic                       clk,
    input  logic                       rst,
    input  logic                       in_valid,
    input  logic [ROW_W-1:0]           in_row,
    input  logic [COL_W-1:0]           in_col,
    input  logic [ROWS*COLS*WORD_W-1:0] in_words,
    output logic                       out_valid,
    output logic [WORD_W-1:0]          out_word
);
    localparam int TILE_ROW_COUNT = (ROWS + TILE_ROWS - 1) / TILE_ROWS;
    localparam int TILE_COL_COUNT = (COLS + TILE_COLS - 1) / TILE_COLS;
    localparam int ROW_LEVELS = $clog2(TILE_ROW_COUNT);
    localparam int COL_LEVELS = $clog2(TILE_COL_COUNT);
    localparam int LEVELS = (ROW_LEVELS > COL_LEVELS ? ROW_LEVELS : COL_LEVELS);
    localparam int ROW_OFFSET_W = $clog2(TILE_ROWS);
    localparam int COL_OFFSET_W = $clog2(TILE_COLS);
    localparam int LEAF_CHOICES = TILE_ROWS * TILE_COLS;
    localparam int LEAF_INDEX_W = LEAF_CHOICES > 1 ? $clog2(LEAF_CHOICES) : 1;

    wire legal_address = ({1'b0, in_row} < (ROW_W+1)'(ROWS)) &&
                         ({1'b0, in_col} < (COL_W+1)'(COLS));

    for (genvar l = 0; l <= LEVELS; l++) begin : g_level
        localparam int NROWS = ((TILE_ROW_COUNT-1) >> l) + 1;
        localparam int NCOLS = ((TILE_COL_COUNT-1) >> l) + 1;
        logic [WORD_W-1:0] words [NROWS][NCOLS];
        logic stage_valid, stage_legal;

        if (l == 0) begin : g_first
            always_ff @(posedge clk) begin
                stage_valid <= !rst && in_valid;
                stage_legal <= legal_address;
            end
        end else begin : g_later
            always_ff @(posedge clk) begin
                stage_valid <= !rst && g_level[l-1].stage_valid;
                stage_legal <= g_level[l-1].stage_legal;
            end
        end

        if (NROWS > 1) begin : g_row_index
            localparam int REMAINING_BITS = $clog2(NROWS);
            logic [REMAINING_BITS-1:0] bits_left;
            if (l == 0) begin : g_first
                always_ff @(posedge clk) bits_left <= REMAINING_BITS'(in_row >> ROW_OFFSET_W);
            end else begin : g_later
                always_ff @(posedge clk)
                    bits_left <= REMAINING_BITS'(g_level[l-1].g_row_index.bits_left >> 1);
            end
        end

        if (NCOLS > 1) begin : g_col_index
            localparam int REMAINING_BITS = $clog2(NCOLS);
            logic [REMAINING_BITS-1:0] bits_left;
            if (l == 0) begin : g_first
                always_ff @(posedge clk) bits_left <= REMAINING_BITS'(in_col >> COL_OFFSET_W);
            end else begin : g_later
                always_ff @(posedge clk)
                    bits_left <= REMAINING_BITS'(g_level[l-1].g_col_index.bits_left >> 1);
            end
        end

        for (genvar r = 0; r < NROWS; r++) begin : g_row
            for (genvar c = 0; c < NCOLS; c++) begin : g_col
                if (l == 0) begin : g_leaf
                    wire [WORD_W-1:0] choices [LEAF_CHOICES];
                    for (genvar i = 0; i < LEAF_CHOICES; i++) begin : g_choice
                        localparam int SRC_R = r*TILE_ROWS + i/TILE_COLS;
                        localparam int SRC_C = c*TILE_COLS + i%TILE_COLS;
                        if (SRC_R < ROWS && SRC_C < COLS) begin : g_in_bounds
                            assign choices[i] = in_words[(SRC_R*COLS+SRC_C)*WORD_W +: WORD_W];
                        end else begin : g_pad
                            assign choices[i] = '0;
                        end
                    end
                    if (LEAF_CHOICES == 1) begin : g_single
                        always_ff @(posedge clk) words[r][c] <= choices[0];
                    end else begin : g_pick
                        wire [LEAF_INDEX_W-1:0] leaf_index =
                            LEAF_INDEX_W'(((int'(in_row) & (TILE_ROWS-1)) << COL_OFFSET_W) |
                                          (int'(in_col) & (TILE_COLS-1)));
                        always_ff @(posedge clk) words[r][c] <= choices[leaf_index];
                    end
                end else begin : g_merge
                    localparam int PREV_ROWS = ((TILE_ROW_COUNT-1) >> (l-1)) + 1;
                    localparam int PREV_COLS = ((TILE_COL_COUNT-1) >> (l-1)) + 1;

                    wire [WORD_W-1:0] children [4];
                    for (genvar i = 0; i < 4; i++) begin : g_child
                        localparam int SRC_R = 2*r + i/2;
                        localparam int SRC_C = 2*c + i%2;
                        if (SRC_R < PREV_ROWS && SRC_C < PREV_COLS) begin : g_use
                            assign children[i] = g_level[l-1].words[SRC_R][SRC_C];
                        end else begin : g_pad
                            assign children[i] = '0;
                        end
                    end
                    wire row_bit, col_bit;
                    if (PREV_ROWS > 1) begin : g_select_row
                        assign row_bit = g_level[l-1].g_row_index.bits_left[0];
                    end else begin : g_one_row
                        assign row_bit = 1'b0;
                    end
                    if (PREV_COLS > 1) begin : g_select_col
                        assign col_bit = g_level[l-1].g_col_index.bits_left[0];
                    end else begin : g_one_col
                        assign col_bit = 1'b0;
                    end
                    always_ff @(posedge clk) words[r][c] <= children[{row_bit, col_bit}];
                end
            end
        end
    end

    assign out_valid = !rst && g_level[LEVELS].stage_valid;
    // Preserve the one-result reservation even for an out-of-range address.
    assign out_word = g_level[LEVELS].stage_legal ? g_level[LEVELS].words[0][0] : '0;

    if (ROWS < 1 || COLS < 1 || WORD_W < 1 || ROW_W < 1 || COL_W < 1 ||
        ROW_W < $clog2(ROWS) || COL_W < $clog2(COLS) || TILE_ROWS < 1 || TILE_COLS < 1 ||
        (TILE_ROWS & (TILE_ROWS-1)) != 0 || (TILE_COLS & (TILE_COLS-1)) != 0) begin : g_invalid_parameters
        initial $fatal(1, "cp_indexed_readout requires positive dimensions and power-of-two tile sizes");
    end
endmodule
