// Registered 3x3 box sum for one row-major grayscale frame at a time.
// A pixel whose trailing window is complete reserves one result slot before
// issue. Synchronous read-first line stores and the sum tree have fixed latency.
module cp_window_sum3x3 #(
    parameter int WIDTH = 32,
    parameter int HEIGHT = 32,
    parameter int PIXEL_W = 8,
    parameter int TAG_W = 16,
    parameter int FIFO_DEPTH = 16,
    localparam int ROW_W = (HEIGHT > 1) ? $clog2(HEIGHT) : 1,
    localparam int COL_W = (WIDTH > 1) ? $clog2(WIDTH) : 1,
    localparam int SUM_W = PIXEL_W + 4
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               start_valid,
    output logic               start_ready,
    input  logic [TAG_W-1:0]   frame_tag,
    output logic               busy,
    input  logic               in_valid,
    output logic               in_ready,
    input  logic [PIXEL_W-1:0] in_pixel,
    output logic               out_valid,
    input  logic               out_ready,
    output logic [SUM_W-1:0]   out_sum,
    output logic [ROW_W-1:0]   out_row,
    output logic [COL_W-1:0]   out_col,
    output logic [TAG_W-1:0]   out_frame_tag
);
    typedef struct packed {
        logic [TAG_W-1:0] tag;
        logic [ROW_W-1:0] row;
        logic [COL_W-1:0] col;
        logic             last;
    } metadata_t;

    localparam int WORD_W = SUM_W + TAG_W + ROW_W + COL_W + 1;

    logic [ROW_W-1:0] input_row;
    logic [COL_W-1:0] input_col;
    logic [TAG_W-1:0] active_tag;
    logic input_done;
    logic reserve_ready, window_exists, pixel_fire, final_pixel, result_last;

    assign start_ready = !busy && !rst;
    assign window_exists = (input_row >= ROW_W'(2)) && (input_col >= COL_W'(2));
    assign in_ready = busy && !input_done && !rst && (!window_exists || reserve_ready);
    assign pixel_fire = in_valid && in_ready;
    assign final_pixel = (input_row == ROW_W'(HEIGHT-1)) && (input_col == COL_W'(WIDTH-1));

    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            input_done <= 1'b0;
            input_row <= '0;
            input_col <= '0;
        end else if (start_valid && start_ready) begin
            busy <= 1'b1;
            input_done <= 1'b0;
            input_row <= '0;
            input_col <= '0;
            active_tag <= frame_tag;
        end else begin
            if (pixel_fire) begin
                if (final_pixel) begin
                    input_done <= 1'b1;
                end else if (input_col == COL_W'(WIDTH-1)) begin
                    input_row <= input_row + 1'b1;
                    input_col <= '0;
                end else begin
                    input_col <= input_col + 1'b1;
                end
            end
            if (out_valid && out_ready && result_last)
                busy <= 1'b0;
        end
    end

    logic [PIXEL_W-1:0] bank_word [0:1];

    for (genvar bank = 0; bank < 2; bank++) begin : g_lines
        logic [PIXEL_W-1:0] line [0:WIDTH-1];
        // Nonblocking assignments implement a synchronous read of the old pixel
        // at the replacement address. The other bank holds the previous row.
        always_ff @(posedge clk) begin
            if (pixel_fire && input_row[0] == 1'(bank))
                line[input_col] <= in_pixel;
            bank_word[bank] <= line[input_col];
        end
    end

    logic read_valid, read_window, read_parity;
    logic [PIXEL_W-1:0] read_bottom;
    metadata_t read_metadata;

    always_ff @(posedge clk) begin
        if (rst)
            read_valid <= 1'b0;
        else
            read_valid <= pixel_fire;
        read_window <= window_exists;
        read_parity <= input_row[0];
        read_bottom <= in_pixel;
        read_metadata <= '{active_tag, input_row-1'b1, input_col-1'b1, final_pixel};
    end

    logic column_valid, column_window;
    logic [PIXEL_W-1:0] column [0:2];
    metadata_t column_metadata;

    always_ff @(posedge clk) begin
        if (rst)
            column_valid <= 1'b0;
        else
            column_valid <= read_valid;
        column_window <= read_window;
        column[0] <= read_parity ? bank_word[1] : bank_word[0];
        column[1] <= read_parity ? bank_word[0] : bank_word[1];
        column[2] <= read_bottom;
        column_metadata <= read_metadata;
    end

    logic [PIXEL_W-1:0] left_one [0:2];
    logic [PIXEL_W-1:0] left_two [0:2];
    logic [PIXEL_W:0] row_pair [0:2];
    logic [PIXEL_W-1:0] right_pixel [0:2];
    logic [PIXEL_W+1:0] row_sum [0:2];
    logic [PIXEL_W+2:0] two_rows;
    logic [PIXEL_W+1:0] last_row;
    logic [SUM_W-1:0] result_sum;
    logic [3:0] sum_valid;
    metadata_t sum_metadata [0:3];

    always_ff @(posedge clk) begin
        for (int i = 0; i < 3; i++) begin
            if (column_valid) begin
                left_one[i] <= column[i];
                left_two[i] <= left_one[i];
            end
            row_pair[i] <= {1'b0, left_one[i]} + {1'b0, left_two[i]};
            right_pixel[i] <= column[i];
            row_sum[i] <= {1'b0, row_pair[i]} + {{2{1'b0}}, right_pixel[i]};
        end

        if (rst)
            sum_valid <= '0;
        else
            sum_valid <= {sum_valid[2:0], column_valid && column_window};

        sum_metadata[0] <= column_metadata;
        for (int stage = 1; stage < 4; stage++)
            sum_metadata[stage] <= sum_metadata[stage-1];

        two_rows <= {1'b0, row_sum[0]} + {1'b0, row_sum[1]};
        last_row <= row_sum[2];
        result_sum <= {1'b0, two_rows} + {{2{1'b0}}, last_row};
    end

    cp_credit_sink #(.DATA_W(WORD_W), .DEPTH(FIFO_DEPTH)) output_queue (
        .clk, .rst,
        .reserve_valid(in_valid && busy && !input_done && window_exists && !rst),
        .reserve_ready,
        .result_valid(sum_valid[3]),
        .result_data({sum_metadata[3], result_sum}),
        .out_valid, .out_ready,
        .out_data({out_frame_tag, out_row, out_col, result_last, out_sum})
    );
endmodule
