`timescale 1ns/1ps

// Exercise the actual public compute_top independently of its implementation.
module tb_p2_argmax96;
    logic clk = 0;
    always #5 clk = ~clk;

    logic rst, in_valid, in_ready, out_valid, out_ready;
    logic [1535:0] values_flat;
    logic [15:0] in_tag, out_tag;
    logic signed [15:0] out_max;
    logic [7:0] out_index;

    compute_top dut (.*);

    typedef struct packed {
        logic [15:0] tag;
        logic [7:0] idx;
        logic signed [15:0] val;
        int accepted;
    } expected_t;
    expected_t pending[$];
    int cycle = 0, completed = 0, previous_retire = 0;
    bit steady, fired, was_stalled;
    logic [39:0] held;
    int unsigned seed = 32'hab122380;

    always @(posedge clk) begin
        expected_t item;
        cycle++;
        fired = in_valid && in_ready && !rst;
        if (rst) begin
            if (out_valid !== 1'b0)
                $fatal(1, "valid result during reset");
            pending.delete();
            was_stalled = 0;
            previous_retire = 0;
        end else begin
            if (was_stalled && (out_valid !== 1'b1 || {out_tag,out_index,out_max} !== held))
                $fatal(1, "output changed while stalled");
            held = {out_tag,out_index,out_max};
            was_stalled = out_valid && !out_ready;
            if (out_valid && out_ready) begin
                if (pending.size() == 0)
                    $fatal(1, "unexpected winner");
                item = pending.pop_front();
                if ({out_tag,out_index,out_max} !== {item.tag,item.idx,item.val})
                    $fatal(1, "winner mismatch actual=%h expected=%h tag=%h",
                           {out_tag,out_index,out_max}, {item.tag,item.idx,item.val}, item.tag);
                if (steady) begin
                    if (cycle-item.accepted > 16)
                        $fatal(1, "winner exceeds ready-sink latency");
                    if (previous_retire != 0 && cycle != previous_retire+1)
                        $fatal(1, "bubble in continuous accepted stream");
                    previous_retire = cycle;
                end
                completed++;
            end
            if (fired) begin
                item = '{tag:in_tag, idx:0, val:$signed(values_flat[0+:16]), accepted:cycle};
                for (int l = 1; l < 96; l++) begin
                    if ($signed(values_flat[16*l+:16]) > item.val) begin
                        item.val = $signed(values_flat[16*l+:16]);
                        item.idx = 8'(l);
                    end
                end
                pending.push_back(item);
            end
        end
    end

    task automatic vector(input int id);
        in_tag = 16'(id);
        if (id < 192) begin
            values_flat = {96{16'h8000}};
            values_flat[(id%96)*16+:16] = (id < 96) ? -16'sd1 : 16'sh7fff;
            if (id >= 64)
                values_flat[((id+1)%96)*16+:16] = 16'sh7fff;
        end else if (id == 192) begin
            values_flat = {96{16'h8000}};
        end else if (id == 193) begin
            values_flat = {96{16'h7fff}};
        end else begin
            for (int l = 0; l < 96; l++) begin
                seed = seed * 32'd1664525 + 32'd1013904223;
                values_flat[l*16+:16] = 16'(seed >> 7);
            end
        end
    endtask

    initial begin
        rst=1; in_valid=0; out_ready=0; steady=0;
        in_tag='0; values_flat='0;
        repeat (3) @(negedge clk);
        rst=0; out_ready=1; steady=1;
        for (int i = 0; i < 200; i++) begin
            vector(i); in_valid=1;
            @(negedge clk);
            if (!fired) $fatal(1, "ready-sink throughput falls below one vector per clock");
        end
        in_valid=0;
        repeat (25) @(negedge clk);
        if (pending.size()!=0) $fatal(1, "result stream did not drain");
        steady=0;
        for (int i = 200; i < 1200; i++) begin
            if (!in_valid || fired) begin
                in_valid = (i%7 != 0);
                if (in_valid) vector(i);
            end
            out_ready=(i%127>43) && (i%5!=0);
            @(negedge clk);
        end
        out_ready=1;
        while (in_valid && !fired) @(negedge clk);
        in_valid=0;
        repeat (100) @(negedge clk);
        if (pending.size()!=0) $fatal(1, "stalled stream did not drain");

        // Reset with an accepted, blocked winner still present.
        out_ready=0; vector(1200); in_valid=1;
        do @(negedge clk); while (!fired);
        in_valid=0;
        repeat (20) @(negedge clk);
        if (!out_valid) $fatal(1, "no winner available during reset exercise");
        rst=1;
        repeat (2) @(negedge clk);
        rst=0; out_ready=1;
        repeat (20) @(negedge clk);
        vector(1201); in_valid=1;
        do @(negedge clk); while (!fired);
        in_valid=0;
        repeat (25) @(negedge clk);
        if (pending.size()!=0) $fatal(1, "recovery result missing");
        $display("PASS public argmax96, %0d checked results", completed);
        $finish;
    end

    initial begin
        #40000;
        $fatal(1, "argmax96 watchdog expired");
    end
endmodule
