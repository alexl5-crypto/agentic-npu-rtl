module tb_byte_rle8;
    bit clk = 0;
    always #5 clk = !clk;

    bit rst = 1, in_valid = 0, out_ready = 0, in_last = 0;
    bit [63:0] in_data;
    bit [3:0] in_count;
    bit [15:0] in_tag;
    wire in_ready, out_valid, out_last;
    wire [127:0] out_pairs;
    wire [3:0] out_count;
    wire [15:0] out_tag;

    compute_top dut (.*);

    typedef struct packed {
        bit [15:0] pair;
        bit [15:0] tag;
        bit last;
    } expected_t;

    expected_t expected[$];
    expected_t ref_pair;
    bit [7:0] model_value;
    int model_len, clock_count, packet_count, pair_count, reset_drops;
    int last_input_cycle, last_output_cycle, max_ready_tail;
    bit [148:0] held;
    bit was_blocked;

    function automatic bit [7:0] generated_byte(input int pattern, input int index);
        case (pattern)
            0: return 8'h41;
            1: return index % 2 == 0 ? 8'h43 : 8'h41;
            2: return (index % 19 >= 7 && index % 19 < 15) ? 8'(-8): 8'(index/19);
            3: return index < 254 ? 8'h12 : index < 510 ? 8'h34 : 8'h12;
            4: return 8'((index * 16173) ^ (index >> 3));
            default: return 8'h0;
        endcase
    endfunction

    task automatic push_run(input bit last);
        expected_t expected_pair;
        expected_pair = '{{model_value, 8'(model_len)}, in_tag, last};
        expected.push_back(expected_pair);
    endtask

    task automatic step(input bit reset, input bit offer, input bit ready, input bit [63:0] payload,
                        input int count, input bit last, input bit [15:0] tag, output bit accepted);
        bit [7:0] current;
        @(negedge clk);
        rst = reset;
        in_valid = offer;
        in_data = payload;
        in_count = 4'(count);
        in_last = last;
        in_tag = tag;
        out_ready = ready;

        @(posedge clk);
        clock_count++;
        accepted = in_valid && in_ready && !rst;
        if (rst) begin
            if (out_valid || in_ready)
                $fatal(1, "reset must suppress visible traffic");
            reset_drops += expected.size() + (model_len != 0 ? 1 : 0);
            expected.delete();
            model_len = 0;
            was_blocked = 0;
        end else begin
            if (was_blocked && (!out_valid || {out_pairs, out_count, out_last, out_tag} !== held))
                $fatal(1, "cycle %0d output changed under stall", clock_count);
            was_blocked = out_valid && !out_ready;
            held = {out_pairs, out_count, out_last, out_tag};

            if (accepted) begin
                for (int i = 0; i < count; i++) begin
                    current = in_data[8*i +: 8];
                    if (model_len != 0 && (current != model_value || model_len == 255)) begin
                        push_run(0);
                        model_len = 0;
                    end
                    model_value = current;
                    model_len++;
                end
                if (in_last) begin
                    push_run(1);
                    model_len = 0;
                    last_input_cycle = clock_count;
                end
            end

            if (out_valid && out_ready) begin
                if (out_count == 0 || out_count > 8)
                    $fatal(1, "illegal emitted count %d", out_count);
                for (int i = 0; i < 8; i++) begin
                    if (i < int'(out_count)) begin
                        if (expected.size() == 0)
                            $fatal(1, "unexpected pair");
                        ref_pair = expected.pop_front();
                        if (out_pairs[16*i +: 16] !== ref_pair.pair || out_tag !== ref_pair.tag ||
                            ((i == int'(out_count)-1) && out_last) != ref_pair.last)
                            $fatal(1, "cycle %0d lane %0d expected %h tag=%h last=%b got %h tag=%h last=%b",
                                   clock_count, i, ref_pair.pair, ref_pair.tag, ref_pair.last,
                                   out_pairs[16*i +: 16], out_tag, out_last);
                        pair_count++;
                    end else if (out_pairs[16*i +: 16] !== 16'b0) begin
                        $fatal(1, "unused output pair %0d was nonzero", i);
                    end
                end
                if (out_last) begin
                    packet_count++;
                    last_output_cycle = clock_count;
                end
            end
        end
    endtask

    task automatic packet(input int bytes, input int pattern, input bit full_rate, input bit partitioned);
        bit [63:0] payload;
        bit [15:0] tag;
        bit offer, pending, accepted, ready;
        int sent, count, starting_packets, tail_latency;
        sent = 0;
        count = 0;
        pending = 0;
        starting_packets = packet_count;
        tag = 16'(1209 + 173*packet_count);
        for (int time_step = 0; time_step < 14000 && packet_count == starting_packets; time_step++) begin
            offer = sent < bytes && (pending || full_rate || $urandom_range(0, 4) != 0);
            ready = full_rate || ((time_step % 140 < 80) && $urandom_range(0, 4) != 0);
            if (offer && !pending) begin
                count = partitioned ? int'($urandom_range(1, 8)) : 8;
                if (count > bytes-sent)
                    count = bytes-sent;
                payload = 64'hfedc_ba98_7654_3210;
                for (int i = 0; i < count; i++)
                    payload[i*8 +: 8] = generated_byte(pattern, sent+i);
            end
            step(0, offer, ready, payload, count, offer && sent+count == bytes, tag, accepted);
            if (full_rate && offer && !accepted)
                $fatal(1, "ready sink stalled on byte %0d of %0d (pattern %0d)", sent, bytes, pattern);
            pending = offer && !accepted;
            if (accepted)
                sent += count;
        end
        if (packet_count != starting_packets+1 || sent != bytes || expected.size() != 0)
            $fatal(1, "packet not fully accepted and retired");
        if (full_rate) begin
            tail_latency = last_output_cycle-last_input_cycle;
            if (tail_latency > 64)
                $fatal(1, "ready-sink deadline %0d exceeds 64 clocks", tail_latency);
            if (tail_latency > max_ready_tail)
                max_ready_tail = tail_latency;
        end
    endtask

    initial begin
        bit accepted, active;
        int accepted_aborts;
        step(1, 0, 0, 0, 0, 0, 0, accepted);
        packet(1, 0, 1, 0);
        packet(8, 0, 1, 0);
        packet(16, 1, 1, 0);
        packet(254, 0, 1, 0);
        packet(255, 0, 1, 0);
        packet(256, 0, 1, 0);
        packet(510, 0, 1, 0);
        packet(511, 0, 1, 0);
        packet(1024, 0, 1, 0);
        packet(1024, 1, 1, 0);
        packet(1024, 3, 1, 0);
        for (int i = 0; i < 100; i++)
            packet(int'($urandom_range(1, 1024)), i % 5, 0, 1);
        repeat (25) begin
            step(0, 1, 0, 64'hab_cd_ab_cd_ab_cd_ab_cd, 8, 0, 16'haa11, accepted);
            accepted_aborts += int'(accepted);
        end
        step(1, 0, 0, 0, 0, 0, 0, accepted);
        repeat (40)
            step(0, 0, 1, 0, 0, 0, 0, accepted);
        packet(7, 1, 1, 0);
        active = expected.size() != 0 || model_len != 0;
        if (active || accepted_aborts == 0 || reset_drops == 0 || packet_count != 112)
            $fatal(1, "incomplete coverage");
        $display("PASS byte_rle8 packets=%0d pairs=%0d reset_discards=%0d max_ready_tail_cycles=%0d",
                 packet_count, pair_count, reset_drops, max_ready_tail);
        $finish;
    end
endmodule
