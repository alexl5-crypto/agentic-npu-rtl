// Reserved scalar response. This variant is for direct row/column requests.
// Break up the selector distribution without delaying the PE sample edge.
module cp_p4_tiled_readout #(
    parameter int ROWS=48, COLS=48,
    parameter bit SEPARATE_COORDS=1
) (
    input logic clk,rst,read_fire,
    input logic [11:0] read_index,
    input logic [ROWS*COLS*48-1:0] words,
    output logic response_valid,
    input logic response_ready,
    output logic [63:0] response
);
    localparam int NR=ROWS/4, NC=COLS/4;
    if (!SEPARATE_COORDS || ROWS%4!=0 || COLS%4!=0 ||
        ROWS<36 || COLS<36 || ROWS>64 || COLS>64) begin : invalid_geometry
        initial $fatal(1,"Expected two six-bit coordinates, 36..64 by 36..64, in full 4x4 tiles");
    end
    wire [3:0] tile_r=read_index[11:8], tile_c=read_index[5:2];
    wire [NR*NC*48-1:0] local_words;
    for (genvar r=0;r<NR;r++) begin : row_tile
        for (genvar c=0;c<NC;c++) begin : col_tile
            // Each tile's coordinate changes independently. Only the tile
            // addressed on T contributes to the response. A valid pulse
            // travels separately, so stale words in other tiles are harmless.
            logic [1:0] row_sel, col_sel;
            always_ff @(posedge clk) begin
                if (tile_r == r && tile_c == c) begin
                    row_sel <= read_index[7:6];
                    col_sel <= read_index[1:0];
                end
            end
            wire [16*48-1:0] tile;
            for (genvar i=0;i<4;i++) begin : pack
                assign tile[i*4*48+:4*48] = words[((4*r+i)*COLS+4*c)*48+:4*48];
            end
            // The first mux sees the previous job at T+1, even if PE(0,0)
            // clears on that same edge. T+2 reduces the tile to one word.
            cp_indexed_readout #(.ROWS(4),.COLS(4),.WORD_W(48),
                .TILE_ROWS(2),.TILE_COLS(2)) leaf (
                .clk,.rst,.in_valid(1'b1),.in_row(row_sel),.in_col(col_sel),
                .in_words(tile),.out_valid(),.out_word(local_words[(r*NC+c)*48+:48]));
        end
    end
    logic [2:0] valid;
    (* shreg_extract="no", max_fanout=192 *) logic [3:0] idx_r[3],idx_c[3];
    always_ff @(posedge clk) begin
        valid <= rst ? 3'b0 : {valid[1:0],read_fire};
        idx_r[0] <= tile_r;
        idx_c[0] <= tile_c;
        for (int i=1;i<3;i++) begin
            idx_r[i]<=idx_r[i-1];
            idx_c[i]<=idx_c[i-1];
        end
    end
    // T+3 through T+6 select among the registered tile results.
    wire selected;
    wire [47:0] result;
    cp_indexed_readout #(.ROWS(NR),.COLS(NC),.WORD_W(48),
        .TILE_ROWS(2),.TILE_COLS(2)) groups (
        .clk,.rst,.in_valid(valid[2]),.in_row(idx_r[2]),.in_col(idx_c[2]),
        .in_words(local_words),.out_valid(selected),.out_word(result));
    logic [47:0] held;
    always_ff @(posedge clk) begin
        if (rst) response_valid <= 0;
        else if (selected) begin
            response_valid <= 1;
            held <= result;
        end else if (response_ready) response_valid <= 0;
    end
    assign response = {{16{held[47]}},held};
endmodule
