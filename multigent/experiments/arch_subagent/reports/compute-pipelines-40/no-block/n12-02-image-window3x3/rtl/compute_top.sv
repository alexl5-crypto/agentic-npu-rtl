module compute_top #(
    parameter int P_FRAME_ROWS   = 32,
    parameter int P_FRAME_COLS   = 32,
    parameter int P_CENTER_ROWS  = 30,
    parameter int P_CENTER_COLS  = 30,
    parameter int P_PIXEL_WIDTH  = 8,
    parameter int P_SUM_WIDTH    = 12,
    parameter int P_TAG_WIDTH    = 16,
    parameter int P_COORD_WIDTH  = 5
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    start_valid,
    output logic                    start_ready,
    input  logic [P_TAG_WIDTH-1:0]  frame_tag,
    output logic                    busy,
    input  logic                    in_valid,
    output logic                    in_ready,
    input  logic [P_PIXEL_WIDTH-1:0] in_pixel,
    output logic                    out_valid,
    input  logic                    out_ready,
    output logic [P_SUM_WIDTH-1:0]  out_sum,
    output logic [P_COORD_WIDTH-1:0] out_row,
    output logic [P_COORD_WIDTH-1:0] out_col,
    output logic [P_TAG_WIDTH-1:0]  out_frame_tag
);

    localparam int TOTAL_PIXELS = P_FRAME_ROWS * P_FRAME_COLS;
    localparam int TOTAL_OUTS   = P_CENTER_ROWS * P_CENTER_COLS;

    localparam int IN_COUNT_W  = (TOTAL_PIXELS <= 1) ? 1 : $clog2(TOTAL_PIXELS + 1);
    localparam int OUT_COUNT_W = (TOTAL_OUTS   <= 1) ? 1 : $clog2(TOTAL_OUTS + 1);
    localparam int ROW_W       = (P_FRAME_ROWS <= 1) ? 1 : $clog2(P_FRAME_ROWS);
    localparam int COL_W       = (P_FRAME_COLS <= 1) ? 1 : $clog2(P_FRAME_COLS);
    localparam int ACC_W       = (P_SUM_WIDTH > (P_PIXEL_WIDTH + 4)) ? P_SUM_WIDTH : (P_PIXEL_WIDTH + 4);

    // Frame lifecycle / counters
    logic active;
    logic [IN_COUNT_W-1:0]  in_count;
    logic [OUT_COUNT_W-1:0] out_count;
    logic [ROW_W-1:0]       in_row;
    logic [COL_W-1:0]       in_col;
    logic [1:0]             row_bank; // in_row mod 3, values 0..2

    // Tag register
    logic [P_TAG_WIDTH-1:0] active_tag;

    // Three line-buffer banks, each depth P_FRAME_COLS
    logic [P_PIXEL_WIDTH-1:0] linebuf_bank0 [0:P_FRAME_COLS-1];
    logic [P_PIXEL_WIDTH-1:0] linebuf_bank1 [0:P_FRAME_COLS-1];
    logic [P_PIXEL_WIDTH-1:0] linebuf_bank2 [0:P_FRAME_COLS-1];

    // 3x3 horizontal shift-register state (two delays per row)
    logic [P_PIXEL_WIDTH-1:0] top_d1, top_d2;
    logic [P_PIXEL_WIDTH-1:0] mid_d1, mid_d2;
    logic [P_PIXEL_WIDTH-1:0] bot_d1, bot_d2;

    // One-tuple output hold registers for stall stability
    logic                     hold_valid;
    logic [P_SUM_WIDTH-1:0]   hold_sum;
    logic [P_COORD_WIDTH-1:0] hold_row;
    logic [P_COORD_WIDTH-1:0] hold_col;
    logic [P_TAG_WIDTH-1:0]   hold_tag;

    // Handshake wires
    logic start_fire, in_fire, out_fire;
    logic stall_pending;

    // Candidate tuple from currently accepted pixel
    logic [1:0] prev1_bank, prev2_bank;
    logic [P_PIXEL_WIDTH-1:0] prev1_pix, prev2_pix;
    logic [P_PIXEL_WIDTH-1:0] top_sample, mid_sample, bot_sample;

    logic                    cand_valid;
    logic [P_SUM_WIDTH-1:0]  cand_sum;
    logic [P_COORD_WIDTH-1:0] cand_row;
    logic [P_COORD_WIDTH-1:0] cand_col;
    logic [P_TAG_WIDTH-1:0]  cand_tag;

    logic [ACC_W-1:0] sum_acc;

    // Ready generation
    assign start_ready = (!rst) && (!active);
    assign start_fire  = start_valid && start_ready;

    assign stall_pending = hold_valid && (!out_ready);

    // Allow first pixel to be accepted on the same cycle as accepted start command.
    assign in_ready  = (!rst) && (active || start_fire) && (in_count < TOTAL_PIXELS) && (!stall_pending);
    assign in_fire   = in_valid && in_ready && (!rst);

    // Bank selection for reads from prior rows
    always_comb begin
        case (row_bank)
            2'd0: begin prev1_bank = 2'd2; prev2_bank = 2'd1; end
            2'd1: begin prev1_bank = 2'd0; prev2_bank = 2'd2; end
            default: begin prev1_bank = 2'd1; prev2_bank = 2'd0; end // row_bank==2
        endcase
    end

    always_comb begin
        case (prev1_bank)
            2'd0: prev1_pix = linebuf_bank0[in_col];
            2'd1: prev1_pix = linebuf_bank1[in_col];
            default: prev1_pix = linebuf_bank2[in_col];
        endcase

        case (prev2_bank)
            2'd0: prev2_pix = linebuf_bank0[in_col];
            2'd1: prev2_pix = linebuf_bank1[in_col];
            default: prev2_pix = linebuf_bank2[in_col];
        endcase
    end

    always_comb begin
        bot_sample = in_pixel;
        mid_sample = (in_row >= 1) ? prev1_pix : '0;
        top_sample = (in_row >= 2) ? prev2_pix : '0;

        cand_valid = in_fire && (in_row >= 2) && (in_col >= 2);
        cand_row   = in_row - 1'b1;
        cand_col   = in_col - 1'b1;
        cand_tag   = active_tag;

        sum_acc = '0;
        sum_acc = sum_acc
                + ACC_W'(top_d2) + ACC_W'(top_d1) + ACC_W'(top_sample)
                + ACC_W'(mid_d2) + ACC_W'(mid_d1) + ACC_W'(mid_sample)
                + ACC_W'(bot_d2) + ACC_W'(bot_d1) + ACC_W'(bot_sample);
        cand_sum = sum_acc[P_SUM_WIDTH-1:0];
    end

    // Output channel behavior: hold tuple if stalled; bypass candidate when possible.
    always_comb begin
        out_valid     = 1'b0;
        out_sum       = '0;
        out_row       = '0;
        out_col       = '0;
        out_frame_tag = '0;

        if (!rst) begin
            if (hold_valid) begin
                out_valid     = 1'b1;
                out_sum       = hold_sum;
                out_row       = hold_row;
                out_col       = hold_col;
                out_frame_tag = hold_tag;
            end else if (cand_valid) begin
                out_valid     = 1'b1;
                out_sum       = cand_sum;
                out_row       = cand_row;
                out_col       = cand_col;
                out_frame_tag = cand_tag;
            end
        end
    end

    assign out_fire = out_valid && out_ready && (!rst);
    assign busy     = active;

    // Sequential state update
    always_ff @(posedge clk) begin
        if (rst) begin
            active     <= 1'b0;
            in_count   <= '0;
            out_count  <= '0;
            in_row     <= '0;
            in_col     <= '0;
            row_bank   <= 2'd0;
            active_tag <= '0;

            top_d1 <= '0; top_d2 <= '0;
            mid_d1 <= '0; mid_d2 <= '0;
            bot_d1 <= '0; bot_d2 <= '0;

            hold_valid <= 1'b0;
            hold_sum   <= '0;
            hold_row   <= '0;
            hold_col   <= '0;
            hold_tag   <= '0;
        end else begin
            // Start accept
            if (start_fire) begin
                active     <= 1'b1;
                active_tag <= frame_tag;
            end

            // Input-side progression
            if (in_fire) begin
                // Line-buffer write (current row bank)
                case (row_bank)
                    2'd0: linebuf_bank0[in_col] <= in_pixel;
                    2'd1: linebuf_bank1[in_col] <= in_pixel;
                    default: linebuf_bank2[in_col] <= in_pixel;
                endcase

                // Shift-register update for 3x3 window tracking
                top_d2 <= top_d1;
                top_d1 <= top_sample;
                mid_d2 <= mid_d1;
                mid_d1 <= mid_sample;
                bot_d2 <= bot_d1;
                bot_d1 <= bot_sample;

                in_count <= in_count + 1'b1;

                if (in_col == (P_FRAME_COLS-1)) begin
                    in_col <= '0;
                    if (in_row == (P_FRAME_ROWS-1)) begin
                        in_row   <= '0;
                        row_bank <= 2'd0;
                    end else begin
                        in_row <= in_row + 1'b1;
                        case (row_bank)
                            2'd0: row_bank <= 2'd1;
                            2'd1: row_bank <= 2'd2;
                            default: row_bank <= 2'd0;
                        endcase
                    end
                end else begin
                    in_col <= in_col + 1'b1;
                end
            end

            // Output hold register management
            if (hold_valid) begin
                if (out_ready) begin
                    if (cand_valid) begin
                        hold_valid <= 1'b1;
                        hold_sum   <= cand_sum;
                        hold_row   <= cand_row;
                        hold_col   <= cand_col;
                        hold_tag   <= cand_tag;
                    end else begin
                        hold_valid <= 1'b0;
                    end
                end
            end else begin
                if (cand_valid && (!out_ready)) begin
                    hold_valid <= 1'b1;
                    hold_sum   <= cand_sum;
                    hold_row   <= cand_row;
                    hold_col   <= cand_col;
                    hold_tag   <= cand_tag;
                end
            end

            // Output retirement count
            if (out_fire) begin
                out_count <= out_count + 1'b1;
            end

            // Frame completion: return to idle only after exact counts are retired.
            if (active) begin
                if (((in_count + (in_fire ? 1'b1 : 1'b0)) == TOTAL_PIXELS) &&
                    ((out_count + (out_fire ? 1'b1 : 1'b0)) == TOTAL_OUTS)) begin
                    active    <= 1'b0;
                    in_count  <= '0;
                    out_count <= '0;
                    in_row    <= '0;
                    in_col    <= '0;
                    row_bank  <= 2'd0;

                    top_d1 <= '0; top_d2 <= '0;
                    mid_d1 <= '0; mid_d2 <= '0;
                    bot_d1 <= '0; bot_d2 <= '0;

                    hold_valid <= 1'b0;
                end
            end
        end
    end

endmodule
