module tb_compact32;
    bit clk = 0;
    always #5 clk = !clk;

    bit rst = 1, in_valid = 0, out_ready = 0;
    wire in_ready, out_valid;
    bit [1023:0] in_data;
    bit [31:0] in_keep;
    bit [15:0] in_tag;
    wire [1023:0] out_data;
    wire [5:0] out_count;
    wire [15:0] out_tag;

    compute_top dut (.*);

    typedef struct packed {
        bit [1023:0] lanes;
        bit [5:0] count;
        bit [15:0] tag;
        int issue_cycle;
    } expected_t;

    expected_t expected[$];
    expected_t model;
    bit blocked;
    bit [1045:0] held_response;
    int clock_count, checked, aborted, max_latency;
    int continuous_last;
    int continuous_checked;

    function automatic bit [31:0] mask_for(input int serial);
        case (serial % 8)
            0: return 32'h0;
            1: return 32'hffff_ffff;
            2: return 32'haaaa_aaaa;
            3: return 32'h5555_5555;
            4: return 32'h1 << (serial % 32);
            5: return 32'hffff_ffff >> (serial % 32);
            default: return 32'hd6e8_2c27 * serial;
        endcase
    endfunction

    task automatic step(input bit reset, input bit offer, input bit sink_ready,
                        input int serial, input bit continuous, output bit accepted);
        int live_lanes, delay_cycles;
        @(negedge clk);
        rst = reset;
        in_valid = offer;
        in_keep = mask_for(serial);
        in_tag = 16'(serial ^ 32'h581a);
        for (int lane = 0; lane < 32; lane++)
            in_data[lane*32 +: 32] = (32'h7feb_352d * serial) ^ (32'h10001 * (lane % 13));
        out_ready = sink_ready;

        @(posedge clk);
        clock_count++;
        accepted = in_valid && in_ready && !rst;
        if (rst) begin
            if (out_valid || in_ready)
                $fatal(1, "reset did not quiesce ports");
            aborted += expected.size();
            expected.delete();
            blocked = 0;
        end else begin
            if (blocked && (!out_valid || {out_data, out_count, out_tag} !== held_response))
                $fatal(1, "cycle %0d stalled response changed", clock_count);
            blocked = out_valid && !out_ready;
            held_response = {out_data, out_count, out_tag};
            if (out_valid && out_ready) begin
                if (expected.size() == 0)
                    $fatal(1, "cycle %0d unexpected result", clock_count);
                model = expected.pop_front();
                if ({out_data, out_count, out_tag} !== {model.lanes, model.count, model.tag})
                    $fatal(1, "cycle %0d tag %h expected count %0d got tag %h count %0d",
                           clock_count, model.tag, model.count, out_tag, out_count);
                checked++;
                if (continuous) begin
                    delay_cycles = clock_count - model.issue_cycle;
                    if (delay_cycles > 24)
                        $fatal(1, "continuous response exceeded 24 clocks");
                    if (delay_cycles > max_latency)
                        max_latency = delay_cycles;
                    if (continuous_last != 0 && clock_count != continuous_last+1)
                        $fatal(1, "continuous output had a bubble");
                    continuous_last = clock_count;
                    continuous_checked++;
                end
            end
            if (accepted) begin
                model = '0;
                live_lanes = 0;
                for (int lane = 0; lane < 32; lane++) begin
                    if (in_keep[lane]) begin
                        model.lanes[live_lanes*32 +: 32] = in_data[lane*32 +: 32];
                        live_lanes++;
                    end
                end
                model.count = 6'(live_lanes);
                model.tag = in_tag;
                model.issue_cycle = clock_count;
                expected.push_back(model);
            end
        end
    endtask

    initial begin
        bit accepted, pending, offer, sink_ready;
        int next_serial;
        step(1, 0, 0, 0, 0, accepted);
        for (int serial = 0; serial < 240; serial++) begin
            step(0, 1, 1, serial, 1, accepted);
            if (!accepted)
                $fatal(1, "continuous input stalled on packet %0d", serial);
        end
        repeat (70)
            step(0, 0, 1, 0, 1, accepted);
        if (continuous_checked != 240)
            $fatal(1, "continuous count is %0d, expected 240", continuous_checked);

        next_serial = 240;
        pending = 0;
        for (int i = 0; i < 1800; i++) begin
            offer = pending || ($urandom_range(0, 4) != 0);
            sink_ready = (i % 170 < 100) && ($urandom_range(0, 3) != 0);
            step(0, offer, sink_ready, next_serial, 0, accepted);
            pending = offer && !accepted;
            if (accepted)
                next_serial++;
        end
        step(1, 0, 0, 0, 0, accepted);
        repeat (70)
            step(0, 0, 1, 0, 0, accepted);
        for (int serial = 0; serial < 70; serial++)
            step(0, 1, 1, serial, 0, accepted);
        repeat (70)
            step(0, 0, 1, 0, 0, accepted);
        if (expected.size() != 0 || aborted == 0 || checked < 600)
            $fatal(1, "coverage checked=%0d reset=%0d pending=%0d", checked, aborted, expected.size());
        $display("PASS compact32 checked=%0d aborted=%0d full_rate_beats=%0d max_no_stall_cycles=%0d",
                 checked, aborted, continuous_checked, max_latency);
        $finish;
    end
endmodule
