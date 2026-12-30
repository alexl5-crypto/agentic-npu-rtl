// Request adapter for the fixed stereo interfaces. A single slot in the
// top reserves the output, so the spatial selectors never have to stall.
module cp_p3_stereo_spatial_readout #(
    parameter int ROWS=40, COLS=56,
    parameter bit SEPARATE_COORDS=0
) (
    input  logic clk,rst,read_fire,
    input  logic [11:0] read_index,
    input  logic [ROWS*COLS*48-1:0] words,
    output logic response_valid,
    input  logic response_ready,
    output logic [63:0] response
);
    // T captures the accepted coordinate. Only these address registers
    // and one valid bit see the request. No bulk result capture is needed.
    logic [5:0] row_q,col_q;
    logic sample_q;
    always_ff @(posedge clk) sample_q <= !rst && read_fire;
    if(SEPARATE_COORDS) begin : direct
        always_ff @(posedge clk) begin
            if(read_fire) {row_q,col_q} <= read_index;
        end
    end else begin : linear
        // Each row has seven groups of eight columns. The small constant
        // table maps group number to {row, group within row}. The loop
        // computes ROM contents at elaboration, with no runtime divider.
        localparam int GROUPS_PER_ROW=COLS/8;
        (* rom_style="distributed" *) logic [8:0] decode [0:511];
        initial begin
            for(int g=0;g<512;g++) begin
                if(g<ROWS*GROUPS_PER_ROW)
                    decode[g]={6'(g/GROUPS_PER_ROW),3'(g%GROUPS_PER_ROW)};
                else decode[g]='0;
            end
        end
        always_ff @(posedge clk) begin
            if(read_fire) begin
                {row_q,col_q[5:3]} <= decode[read_index[11:3]];
                col_q[2:0] <= read_index[2:0];
            end
        end
    end

    // T+1 samples the pre-clear sums even on a simultaneous restart.
    // The 40x56 grid reduces to 20x28, 10x14, 5x7, 3x4, 2x2 and 1x1.
    wire selected_valid;
    wire [47:0] selected_word;
    cp_indexed_readout #(
        .ROWS(ROWS),.COLS(COLS),.WORD_W(48),.TILE_ROWS(2),.TILE_COLS(2)
    ) spatial (
        .clk,.rst,.in_valid(sample_q),.in_row(row_q),.in_col(col_q),
        .in_words(words),.out_valid(selected_valid),.out_word(selected_word)
    );

    // T+7 transfers the T+6 root into the stallable output register.
    // The wrapper will only admit another request after this one retires.
    logic [47:0] held;
    always_ff @(posedge clk) begin
        if(rst) response_valid <= 0;
        else if(selected_valid) begin
            held <= selected_word;
            response_valid <= 1;
        end else if(response_ready) response_valid <= 0;
    end
    assign response={{16{held[47]}},held};
endmodule
