module tb_image_window3x3;
    bit clk = 0;
    always #5 clk = !clk;

    bit rst = 1, start_valid = 0, in_valid = 0, out_ready = 0;
    bit [15:0] frame_tag;
    bit [7:0] in_pixel;
    wire start_ready, busy, in_ready, out_valid;
    wire [11:0] out_sum;
    wire [4:0] out_row, out_col;
    wire [15:0] out_frame_tag;

    compute_top dut (.*);

    typedef struct packed {
        bit [11:0] sum;
        bit [4:0] row;
        bit [4:0] col;
        bit [15:0] tag;
    } result_t;

    result_t expected[$];
    result_t model, held;
    bit blocked, frame_open;
    bit [7:0] model_image [0:31][0:31];
    bit [15:0] model_tag;
    int clock_count, start_cycle, pixels, frame_results, total_completed;
    int current_retire_cycle, seen_outputs, aborted_outputs;

    function automatic bit [7:0] pixel_for(input int image_id, input int i);
        if (image_id == 2)
            return 8'hff;
        return 8'(image_id * 79 + (i / 32) * 41 + (i % 32) * 13 + (i* i));
    endfunction

    task automatic step(input bit reset, input bit start, input bit [15:0] tag,
                        input bit offer, input bit [7:0] pixel, input bit ready, output bit accepted);
        int sum, row, col;
        @(negedge clk);
        rst = reset;
        start_valid = start;
        frame_tag = tag;
        in_valid = offer;
        in_pixel = pixel;
        out_ready = ready;
        @(posedge clk);
        clock_count++;
        accepted = in_valid && in_ready && !rst;
        if (rst) begin
            if (out_valid || in_ready || start_ready)
                $fatal(1, "reset did not quiesce ports");
            aborted_outputs += expected.size();
            expected.delete();
            blocked = 0;
            frame_open = 0;
        end else begin
            if (busy != frame_open || start_ready == frame_open)
                $fatal(1, "cycle %0d frame handshake expected busy %b got %b", clock_count, frame_open, busy);
            if (blocked && (!out_valid || {out_sum, out_row, out_col, out_frame_tag} !== held))
                $fatal(1, "cycle %0d stalled output changed", clock_count);
            blocked = out_valid && !out_ready;
            held = {out_sum, out_row, out_col, out_frame_tag};
            if (start_valid && start_ready) begin
                if (expected.size() != 0 || accepted)
                    $fatal(1, "premature new frame");
                pixels = 0;
                frame_results = 0;
                model_tag = frame_tag;
                frame_open = 1;
                start_cycle = clock_count;
            end
            if (accepted) begin
                if (!frame_open || pixels >= 1024)
                    $fatal(1, "unexpected input pixel");
                row = pixels / 32;
                col = pixels % 32;
                model_image[row][col] = in_pixel;
                pixels++;
                if (row >= 2 && col >= 2) begin
                    sum = 0;
                    for (int rr = row-2; rr <= row; rr++)
                        for (int cc = col-2; cc <= col; cc++)
                            sum += int'(model_image[rr][cc]);
                    model = '{12'(sum), 5'(row-1), 5'(col-1), model_tag};
                    expected.push_back(model);
                end
            end
            if (out_valid && out_ready) begin
                if (expected.size() == 0)
                    $fatal(1, "cycle %0d produced a result without a full window", clock_count);
                model = expected.pop_front();
                if ({out_sum, out_row, out_col, out_frame_tag} !== model)
                    $fatal(1, "cycle %0d expected (%0d,%0d)=%d tag=%h got (%0d,%0d)=%d tag=%h",
                           clock_count, model.row, model.col, model.sum, model.tag,
                           out_row, out_col, out_sum, out_frame_tag);
                frame_results++;
                seen_outputs++;
                if (frame_results == 900) begin
                    if (!frame_open || pixels != 1024 || expected.size() != 0)
                        $fatal(1, "frame ended with incorrect accounting");
                    frame_open = 0;
                    current_retire_cycle = clock_count;
                    total_completed++;
                end
            end
        end
    endtask

    task automatic run_frame(input int image_id, input bit streaming);
        bit pending, offered, sink_ready, accepted;
        int consumed;
        bit [15:0] tag;
        tag = 16'(16'h8412 + 19 * image_id);
        step(0, 1, tag, 0, 0, 1, accepted);
        if (!frame_open)
            $fatal(1, "new frame refused");
        consumed = 0;
        pending = 0;
        for (int i = 0; i < 10000 && frame_open; i++) begin
            offered = consumed < 1024 && (pending || streaming || $urandom_range(0, 4) != 0);
            sink_ready = streaming || ((i % 120 < 75) && $urandom_range(0, 4) != 0);
            step(0, 0, 0, offered, pixel_for(image_id, consumed), sink_ready, accepted);
            if (offered && streaming && !accepted)
                $fatal(1, "continuous frame input paused at pixel %0d", consumed);
            pending = offered && !accepted;
            if (accepted)
                consumed++;
        end
        if (frame_open || consumed != 1024 || frame_results != 900)
            $fatal(1, "frame failed to finish");
        if (streaming && current_retire_cycle - start_cycle > 1100)
            $fatal(1, "streaming frame missed deadline");
    endtask

    initial begin
        bit accepted;
        int no_stall_cycles, stalled_pixels;
        step(1, 0, 0, 0, 0, 0, accepted);
        run_frame(1, 1);
        no_stall_cycles = current_retire_cycle - start_cycle;
        run_frame(2, 0);

        step(0, 1, 16'h6a19, 0, 0, 0, accepted);
        stalled_pixels = 0;
        repeat (190) begin
            step(0, 0, 0, 1, pixel_for(3, stalled_pixels), 0, accepted);
            if (accepted)
                stalled_pixels++;
        end
        step(1, 0, 0, 0, 0, 0, accepted);
        repeat (25)
            step(0, 0, 0, 0, 0, 1, accepted);
        run_frame(4, 0);
        if (total_completed != 3 || seen_outputs != 2700 || aborted_outputs == 0)
            $fatal(1, "coverage completed=%0d outputs=%0d dropped=%0d",
                   total_completed, seen_outputs, aborted_outputs);
        $display("PASS image_window3x3 frames=%0d outputs=%0d reset_abort=%0d full_rate_frame_cycles=%0d",
                 total_completed, seen_outputs, aborted_outputs, no_stall_cycles);
        $finish;
    end
endmodule
