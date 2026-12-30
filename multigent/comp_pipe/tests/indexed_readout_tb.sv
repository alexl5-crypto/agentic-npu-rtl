`timescale 1ns/1ps

module indexed_readout_exercise #(
    parameter int ROWS = 32,
    parameter int COLS = 48,
    parameter int TILE_ROWS = 4,
    parameter int TILE_COLS = 4,
    parameter int WORD_W = 48
) (
    input logic clk,
    output logic finished
);
    localparam int ROW_W = ROWS > 1 ? $clog2(ROWS) : 1;
    localparam int COL_W = COLS > 1 ? $clog2(COLS) : 1;
    localparam int ROW_STAGES = $clog2((ROWS+TILE_ROWS-1)/TILE_ROWS);
    localparam int COL_STAGES = $clog2((COLS+TILE_COLS-1)/TILE_COLS);
    localparam int OBSERVED_LATENCY = 1 + (ROW_STAGES > COL_STAGES ? ROW_STAGES : COL_STAGES);
    logic rst, in_valid, out_valid;
    logic [ROW_W-1:0] in_row;
    logic [COL_W-1:0] in_col;
    logic [ROWS*COLS*WORD_W-1:0] in_words;
    logic [WORD_W-1:0] out_word;

    cp_indexed_readout #(
        .ROWS(ROWS), .COLS(COLS), .TILE_ROWS(TILE_ROWS), .TILE_COLS(TILE_COLS), .WORD_W(WORD_W)
    ) dut (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_row(in_row), .in_col(in_col),
        .in_words(in_words), .out_valid(out_valid), .out_word(out_word)
    );

    typedef struct packed {
        logic [WORD_W-1:0] value;
        int due;
    } expected_t;
    expected_t pending[$];
    int cycle = 0;
    int transactions = 0;

    always @(posedge clk) begin
        expected_t token;
        bit due;
        cycle++;
        if (rst) begin
            if (out_valid !== 1'b0)
                $fatal(1, "out_valid during synchronous reset");
            pending.delete();
        end else begin
            due = (pending.size() != 0) && (pending[0].due == cycle);
            if (out_valid !== due)
                $fatal(1, "readout valid mismatch at cycle %d shape %dx%d", cycle, ROWS, COLS);
            if (due) begin
                token = pending.pop_front();
                if (out_word !== token.value)
                    $fatal(1, "bad snapshot %dx%d at cycle %d got=%h expected=%h",
                           ROWS, COLS, cycle, out_word, token.value);
                transactions++;
            end
            if (in_valid) begin
                token.due = cycle + OBSERVED_LATENCY;
                token.value = '0;
                if (int'(in_row) < ROWS && int'(in_col) < COLS)
                    token.value = in_words[(int'(in_row)*COLS + int'(in_col))*WORD_W +: WORD_W];
                pending.push_back(token);
            end
        end
    end

    task automatic issue(input int row_coord, col_coord, epoch, input bit valid);
        in_row = ROW_W'(row_coord);
        in_col = COL_W'(col_coord);
        in_valid = valid;
        // Every source can change after each acceptance. This distinguishes
        // sampling the selected live value from sampling the address alone.
        for (int i = 0; i < ROWS*COLS; i++)
            in_words[i*WORD_W +: WORD_W] = WORD_W'(epoch) * WORD_W'(317) + WORD_W'(i * 37);
        @(negedge clk);
    endtask

    initial begin
        finished = 0;
        rst = 1;
        in_valid = 0;
        for (int i = 0; i < ROWS*COLS; i++)
            in_words[i*WORD_W +: WORD_W] = '0;
        in_row = '0;
        in_col = '0;
        repeat (2) @(negedge clk);
        rst = 0;
        for (int r = 0; r < ROWS; r++) begin
            for (int c = 0; c < COLS; c++)
                issue(r, c, r*COLS+c, 1);
        end
        // Mix bubbles, repeated coordinates and encodable illegal coordinates.
        for (int i = 0; i < 128; i++) begin
            issue((i * 17) % (2**ROW_W), (i * 23) % (2**COL_W),
                  i + 2048, (i % 3) != 2);
        end
        // A reset immediately after issuing a read must discard that token.
        issue(ROWS-1, COLS-1, 5000, 1);
        rst = 1;
        in_valid = 0;
        @(negedge clk);
        rst = 0;
        issue(ROWS-1, COLS-1, 6000, 1);
        in_valid = 0;
        repeat (OBSERVED_LATENCY+2) @(negedge clk);
        if (pending.size() != 0)
            $fatal(1, "indexed readout did not drain");
        $display("PASS indexed readout %dx%d tiles=%dx%d observed latency=%0d reads=%0d",
                 ROWS, COLS, TILE_ROWS, TILE_COLS, OBSERVED_LATENCY, transactions);
        finished = 1;
    end
endmodule

module indexed_readout_tb;
    logic clk = 0;
    always #5 clk = ~clk;
    wire [3:0] finished;
    indexed_readout_exercise u_qkv (.clk(clk), .finished(finished[0]));
    indexed_readout_exercise #(.ROWS(5), .COLS(9), .WORD_W(11), .TILE_ROWS(4), .TILE_COLS(2))
        u_ragged (.clk(clk), .finished(finished[1]));
    indexed_readout_exercise #(.ROWS(5), .COLS(11), .WORD_W(23), .TILE_ROWS(1), .TILE_COLS(1))
        u_single_word_tile (.clk(clk), .finished(finished[2]));
    indexed_readout_exercise #(.ROWS(1), .COLS(1), .WORD_W(7), .TILE_ROWS(1), .TILE_COLS(1))
        u_singleton (.clk(clk), .finished(finished[3]));

    initial begin
        wait (&finished);
        $finish;
    end
    initial begin
        #100000;
        $fatal(1, "indexed readout timeout: finished=%b", finished);
    end
endmodule
