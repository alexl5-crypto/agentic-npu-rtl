`timescale 1ns/1ps
module tb_p4_dot128_reference;
    logic clk=0, rst, in_valid, in_ready, out_valid, out_ready;
    logic [2047:0] a_flat, b_flat;
    logic [15:0] in_tag, out_tag;
    logic signed [47:0] out_sum;
    always #5 clk=~clk;
    compute_top dut (.*);

    // Evaluate a signed 64-bit reference sum at the external handshake.
    typedef struct packed {logic [15:0] tag; longint value; int arrival;} item_t;
    item_t pending[$];
    bit fired, stalled, steady;
    logic [63:0] held;
    int cycle=0, checked=0, accepted=0, dropped=0, prev=0;
    always @(posedge clk) begin
        item_t item;
        longint acc, x, y;
        cycle++;
        fired = in_ready && in_valid && !rst;
        if (rst) begin
            if (out_valid !== 1'b0) $fatal(1,"output during reset");
            dropped += pending.size();
            pending.delete();
            stalled=0; prev=0;
        end else begin
            if (stalled && (!out_valid || held!=={out_tag,out_sum})) $fatal(1,"stall changed result");
            held={out_tag,out_sum};
            stalled=out_valid && !out_ready;
            if (out_valid && out_ready) begin
                if (!pending.size()) $fatal(1,"duplicate output");
                item=pending.pop_front();
                if ({out_tag,out_sum} !== {item.tag,item.value[47:0]}) $fatal(1,"wrong sum or tag %h",item.tag);
                if (steady && (cycle-item.arrival > 16 || cycle-item.arrival < 1 || (prev!=0 && cycle!=prev+1)))
                    $fatal(1,"continuous stream latency or throughput");
                prev=cycle;
                checked++;
            end
            if (fired) begin
                acc=0;
                for (int i=0;i<128;i++) begin
                    x=64'($signed(a_flat[16*i+:16]));
                    y=64'($signed(b_flat[16*i+:16]));
                    acc += x*y;
                end
                pending.push_back('{tag:in_tag,value:acc,arrival:cycle});
                accepted++;
            end
        end
    end

    task automatic drive(input int id);
        in_tag=16'(id*257+17);
        for (int l=0;l<128;l++) begin
            if (id<4) begin
                a_flat[16*l+:16]=id[0] ? 16'h8000 : 16'h7fff;
                b_flat[16*l+:16]=id[1] ? 16'h8000 : 16'h7fff;
            end else if (id<132) begin
                a_flat[16*l+:16]=(id-4==l) ? 16'h8000 : 16'h0;
                b_flat[16*l+:16]=16'hffff;
            end else begin
                a_flat[16*l+:16]=16'($urandom);
                b_flat[16*l+:16]=16'($urandom);
            end
        end
    endtask

    initial begin
        rst=1; in_valid=0; out_ready=0; steady=0; a_flat=0; b_flat=0; in_tag=0;
        repeat (3) @(negedge clk);
        rst=0; out_ready=1; steady=1;
        for (int i=0;i<256;i++) begin
            drive(i); in_valid=1;
            @(negedge clk);
            if (!fired) $fatal(1,"missed full-rate admission");
        end
        in_valid=0;
        repeat (20) @(negedge clk);
        if (pending.size() != 0 || checked!=256) $fatal(1,"continuous stream did not drain");
        steady=0;
        for (int i=0;i<1300;i++) begin
            if (!in_valid || fired) begin
                in_valid=(i%5!=0);
                drive(256+i);
            end
            out_ready=(i%139>53) && (i%7!=0);
            @(negedge clk);
        end
        out_ready=1;
        while (in_valid && !fired) @(negedge clk);
        in_valid=0;
        repeat (70) @(negedge clk);
        if (pending.size()!=0) $fatal(1,"stalled stream did not drain");
        out_ready=0; in_valid=1;
        for (int i=0;i<35;i++) begin
            if (i==0 || fired) drive(2000+i);
            @(negedge clk);
        end
        if (!out_valid || pending.size()<2) $fatal(1,"blocked reset not exercised");
        rst=1; in_valid=0;
        repeat (2) @(negedge clk);
        rst=0; out_ready=1;
        repeat (20) @(negedge clk);
        for (int i=0;i<30;i++) begin
            drive(3000+i); in_valid=1;
            @(negedge clk);
            if (!fired) $fatal(1,"input lost after reset");
        end
        in_valid=0;
        repeat (25) @(negedge clk);
        if (pending.size()!=0 || accepted!=checked+dropped) $fatal(1,"missing result");
        $display("PASS dot128 checked %0d results, flushed %0d", checked,dropped);
        $finish;
    end
    initial begin #40000; $fatal(1,"dot64 watchdog"); end
endmodule
