`timescale 1ns/1ps

module argmax_exercise #(
    parameter int LANES = 64,
    parameter int INDEX_BITS = LANES > 1 ? $clog2(LANES) : 1,
    parameter bit USE_CREDITS = 1,
    parameter int FIFO_DEPTH = 16,
    parameter int SEED = 32'h34ab168e,
    parameter bit TEST_PEAK_RATE = 1
) (
    input logic clk,
    output logic finished
);
    logic rst, in_valid, in_ready, out_valid, out_ready;
    logic [LANES*16-1:0] values_flat;
    logic [15:0] in_tag, out_tag;
    logic signed [15:0] out_max;
    logic [INDEX_BITS-1:0] out_index;

    cp_argmax_tree #(
        .LANES(LANES), .INDEX_BITS(INDEX_BITS), .USE_CREDITS(USE_CREDITS),
        .OUT_FIFO_DEPTH(FIFO_DEPTH)
    ) dut (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_ready(in_ready),
        .values_flat(values_flat), .in_tag(in_tag), .out_valid(out_valid),
        .out_ready(out_ready), .out_max(out_max), .out_index(out_index), .out_tag(out_tag)
    );

    typedef struct packed {
        int issued;
        logic [15:0] tag;
        logic [INDEX_BITS-1:0] index;
        logic signed [15:0] value;
    } expected_t;

    expected_t expected[$];
    int cycle = 0;
    int accepted = 0;
    int received = 0;
    int last_steady_retire;
    bit source_fired;
    bit previous_stall = 0;
    logic [31+INDEX_BITS:0] previous_result;
    bit steady_mode = 0;
    int unsigned random_state = SEED;

    function automatic int unsigned step_random(input int unsigned state);
        int unsigned next_state;
        next_state = state ^ (state << 13);
        next_state = next_state ^ (next_state >> 17);
        return next_state ^ (next_state << 5);
    endfunction

    // Direct linear scan from the prompt. The DUT implements a binary tree.
    function automatic expected_t oracle(
        input logic [LANES*16-1:0] lanes,
        input logic [15:0] tag,
        input int issued
    );
        expected_t item;
        item.issued = issued;
        item.tag = tag;
        item.index = '0;
        item.value = $signed(lanes[0 +: 16]);
        for (int i = 1; i < LANES; i++) begin
            if ($signed(lanes[16*i +: 16]) > item.value) begin
                item.index = INDEX_BITS'(i);
                item.value = $signed(lanes[16*i +: 16]);
            end
        end
        return item;
    endfunction

    always @(posedge clk) begin
        expected_t item;
        cycle++;
        source_fired = in_valid && in_ready && !rst;
        if (rst) begin
            if (out_valid !== 1'b0 || in_ready !== 1'b0)
                $fatal(1, "interface enabled during reset, profile=%0b lanes=%0d", USE_CREDITS, LANES);
            expected.delete();
            previous_stall = 0;
            last_steady_retire = 0;
        end else begin
            if (previous_stall &&
                (out_valid !== 1'b1 || {out_tag, out_index, out_max} !== previous_result))
                $fatal(1, "output changed while stalled, profile=%0b lanes=%0d", USE_CREDITS, LANES);
            previous_stall = out_valid && !out_ready;
            previous_result = {out_tag, out_index, out_max};

            if (out_valid && out_ready) begin
                if (expected.size() == 0)
                    $fatal(1, "unrequested output tag %h, profile=%0b lanes=%0d", out_tag, USE_CREDITS, LANES);
                item = expected.pop_front();
                if ({out_tag, out_index, out_max} !== {item.tag, item.index, item.value})
                    $fatal(1, "profile=%0b lanes=%0d got tag=%h idx=%d value=%d expected tag=%h idx=%d value=%d",
                           USE_CREDITS, LANES, out_tag, out_index, out_max, item.tag, item.index, item.value);
                if (steady_mode) begin
                    if ((cycle - item.issued) > 16)
                        $fatal(1, "argmax response exceeded 16 cycles with ready sink");
                    if (last_steady_retire != 0 && cycle != last_steady_retire + 1)
                        $fatal(1, "output bubble during sustained throughput test");
                    last_steady_retire = cycle;
                end
                received++;
            end

            if (source_fired) begin
                expected.push_back(oracle(values_flat, in_tag, cycle));
                accepted++;
            end
        end
    end

    task automatic drive_item(input int sequence_no);
        in_tag = 16'(sequence_no);
        if (sequence_no < LANES) begin
            // A unique winner at each index amid signed negative extrema.
            values_flat = {LANES{16'h8000}};
            values_flat[16*sequence_no +: 16] = -16'sd1;
        end else if (sequence_no < 2*LANES) begin
            // Lowest-index ties, including ties that cross tree branches.
            values_flat = {LANES{16'h8000}};
            values_flat[16*(sequence_no-LANES) +: 16] = 16'h7fff;
            values_flat[16*(LANES-1) +: 16] = 16'h7fff;
        end else if (sequence_no == 2*LANES) begin
            values_flat = {LANES{16'hffff}};
        end else if (sequence_no == 2*LANES+1) begin
            values_flat = {LANES{16'h7fff}};
        end else begin
            for (int i = 0; i < LANES; i++) begin
                random_state = step_random(random_state);
                values_flat[16*i +: 16] = 16'(random_state);
            end
        end
    endtask

    task automatic drained;
        repeat (80) @(negedge clk);
        if (expected.size() != 0 || out_valid)
            $fatal(1, "test failed to drain, profile=%0b lanes=%0d depth=%0d",
                   USE_CREDITS, LANES, FIFO_DEPTH);
    endtask

    initial begin
        finished = 0;
        rst = 1;
        in_valid = 0;
        out_ready = 0;
        values_flat = '0;
        in_tag = '0;
        repeat (3) @(negedge clk);
        rst = 0;
        out_ready = 1;

        if (TEST_PEAK_RATE) begin
            steady_mode = 1;
            for (int t = 0; t < 2*LANES+128; t++) begin
                drive_item(t);
                in_valid = 1;
                @(negedge clk);
                if (!source_fired)
                    $fatal(1, "input bubble during sustained throughput test");
            end
            in_valid = 0;
            drained();
            steady_mode = 0;
        end

        // Pressure with arbitrary, reproducible bubbles. A refused beat is
        // retained until handshaken, including during the long full stop.
        for (int t = 0; t < 2200; t++) begin
            if (!in_valid || source_fired) begin
                random_state = step_random(random_state);
                in_valid = (random_state[2:0] != 0);
                if (in_valid)
                    drive_item(t + 1024);
            end
            random_state = step_random(random_state);
            out_ready = (t % 223 > 85) && (random_state[1:0] != 0);
            @(negedge clk);
        end
        out_ready = 1;
        while (in_valid && !source_fired) @(negedge clk);
        in_valid = 0;
        drained();

        // Fill again, reset with pending work, then require correct recovery.
        out_ready = 0;
        in_valid = 1;
        drive_item(5140);
        repeat (70) begin
            @(negedge clk);
            if (source_fired)
                drive_item(5140 + accepted);
        end
        if (expected.size() == 0 || !out_valid)
            $fatal(1, "reset exercise did not fill the output");
        rst = 1;
        in_valid = 0;
        repeat (2) @(negedge clk);
        rst = 0;
        out_ready = 1;
        drained();
        drive_item(1);
        in_valid = 1;
        do @(negedge clk); while (!source_fired);
        in_valid = 0;
        drained();

        $display("PASS argmax lanes=%0d credit=%0b depth=%0d accepted=%0d received=%0d (difference flushed by reset)",
                 LANES, USE_CREDITS, FIFO_DEPTH, accepted, received);
        finished = 1;
    end
endmodule

module argmax_tb;
    logic clk = 0;
    always #5 clk = ~clk;
    wire [4:0] finished;
    argmax_exercise #(.INDEX_BITS(8)) u_64_credit (.clk(clk), .finished(finished[0]));
    argmax_exercise #(.INDEX_BITS(8), .USE_CREDITS(0), .SEED(32'hca8ef334))
        u_64_elastic (.clk(clk), .finished(finished[1]));
    argmax_exercise #(.LANES(7), .FIFO_DEPTH(13), .SEED(32'hdda8ee45))
        u_ragged_credit (.clk(clk), .finished(finished[2]));
    argmax_exercise #(.LANES(7), .USE_CREDITS(0), .SEED(32'hd65fc892))
        u_ragged_elastic (.clk(clk), .finished(finished[3]));
    argmax_exercise #(.LANES(1), .FIFO_DEPTH(1), .SEED(32'h11aa8088), .TEST_PEAK_RATE(0))
        u_singleton (.clk(clk), .finished(finished[4]));

    initial begin
        wait (&finished);
        $finish;
    end
    initial begin
        #100000;
        $fatal(1, "argmax test timeout: finished=%b", finished);
    end
endmodule
