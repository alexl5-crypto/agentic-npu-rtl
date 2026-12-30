`timescale 1ns/1ps
module tb_p2_groups8x16;
    logic clk=0, rst;
    logic [7:0] in_valid, in_ready, out_valid, out_ready;
    logic [2047:0] a_flat, b_flat;
    logic [95:0] in_tags, out_tags;
    logic [383:0] out_sums;
    always #5 clk=~clk;
    compute_top dut (.*);

    logic [7:0] fired, stalled, steady;
    logic [59:0] expected [8][64], held [8];
    int arrival [8][64], prev [8], read_index [8], write_index [8];
    int cycle=0, checked=0, accepted=0, dropped=0;

    // One external reference queue per group. These counters are independent
    // of DUT latency, internal valid signals, and the count of physical stages.
    always @(posedge clk) begin
        longint acc, x, y;
        logic [59:0] reply;
        cycle++;
        fired=(in_valid & in_ready) & {8{!rst}};
        for (int g=0;g<8;g++) begin
            if (rst) begin
                if (out_valid[g] !== 1'b0) $fatal(1,"output during reset");
                dropped+=write_index[g]-read_index[g];
                read_index[g]=0; write_index[g]=0; prev[g]=0; stalled[g]=0;
            end else begin
                reply={out_tags[12*g+:12],out_sums[48*g+:48]};
                if (stalled[g] && (!out_valid[g] || held[g]!==reply))
                    $fatal(1,"stalled result changed on group %0d",g);
                held[g]=reply;
                stalled[g]=out_valid[g] && !out_ready[g];
                if (out_valid[g] && out_ready[g]) begin
                    if (read_index[g]==write_index[g]) $fatal(1,"duplicate group %0d",g);
                    if (expected[g][read_index[g]%64] !== reply)
                        $fatal(1,"sum/tag mismatch in group %0d, result %0d",g,read_index[g]);
                    if (steady[g] && (cycle-arrival[g][read_index[g]%64]>16 ||
                        (prev[g]!=0 && cycle!=prev[g]+1))) $fatal(1,"latency/rate on %0d",g);
                    prev[g]=cycle; read_index[g]++; checked++;
                end
                if (fired[g]) begin
                    if (write_index[g]-read_index[g]>=64) $fatal(1,"test queue full");
                    acc=0;
                    for (int i=0;i<16;i++) begin
                        x=64'($signed(a_flat[256*g+16*i+:16]));
                        y=64'($signed(b_flat[256*g+16*i+:16]));
                        acc+=x*y;
                    end
                    expected[g][write_index[g]%64]={in_tags[12*g+:12],acc[47:0]};
                    arrival[g][write_index[g]%64]=cycle;
                    write_index[g]++; accepted++;
                end
            end
        end
    end

    task automatic drive(input int g, input int id);
        in_tags[12*g+:12]=12'(id*119+g*401);
        for (int l=0;l<16;l++) begin
            if (id<4) begin
                a_flat[256*g+16*l+:16]=id[0] ? 16'h8000 : 16'h7fff;
                b_flat[256*g+16*l+:16]=id[1] ? 16'h8000 : 16'h7fff;
            end else if (id<20) begin
                a_flat[256*g+16*l+:16]=(l==(id-4+g)%16) ? 16'h8000 : 0;
                b_flat[256*g+16*l+:16]=16'h8000;
            end else begin
                a_flat[256*g+16*l+:16]=16'($urandom);
                b_flat[256*g+16*l+:16]=16'($urandom);
            end
        end
    endtask

    task automatic drain;
        out_ready='1;
        while (in_valid!=0) begin
            in_valid=in_valid & ~fired;
            @(negedge clk);
        end
        repeat (70) @(negedge clk);
        for (int g=0;g<8;g++)
            if (read_index[g]!=write_index[g]) $fatal(1,"group missing at drain %0d",g);
    endtask

    initial begin
        rst=1; in_valid='0; out_ready='0; steady='0; a_flat='0; b_flat='0; in_tags='0;
        for (int g=0;g<8;g++) begin read_index[g]=0; write_index[g]=0; end
        repeat (3) @(negedge clk);
        rst=0; out_ready='1; steady='1;
        for (int i=0;i<240;i++) begin
            for (int g=0;g<8;g++) drive(g,i);
            in_valid='1;
            @(negedge clk);
            if (fired!=='1) $fatal(1,"all-ready throughput");
        end
        // Block row 3 until it saturates while the other seven remain busy.
        out_ready=8'hf7; steady=8'hf7;
        for (int i=240;i<420;i++) begin
            for (int g=0;g<8;g++) if (fired[g]) drive(g,i);
            @(negedge clk);
            if ((fired & 8'hf7)!=8'hf7) $fatal(1,"cross-group blocking");
        end
        if (fired[3] || !out_valid[3]) $fatal(1,"isolated stall not exercised");
        steady='0;
        drain();
        for (int i=0;i<1200;i++) begin
            for (int g=0;g<8;g++) begin
                if (!in_valid[g] || fired[g]) begin
                    in_valid[g]=(i+g)%5!=0;
                    drive(g,i+600);
                end
                out_ready[g]=((i+17*g)%113>40) && ((i+g)%7!=0);
            end
            @(negedge clk);
        end
        drain();
        out_ready='0; in_valid='1;
        for (int i=0;i<40;i++) begin
            for (int g=0;g<8;g++) if (i==0 || fired[g]) drive(g,i+2200);
            @(negedge clk);
        end
        if (out_valid!=='1) $fatal(1,"blocked reset not exercised");
        rst=1; in_valid='0;
        repeat (2) @(negedge clk);
        rst=0; out_ready='1;
        repeat (20) @(negedge clk);
        steady='1;
        for (int i=0;i<30;i++) begin
            for (int g=0;g<8;g++) drive(g,i+3000);
            in_valid='1;
            @(negedge clk);
            if (fired!=='1) $fatal(1,"post-reset admission");
        end
        drain();
        if (accepted!=checked+dropped) $fatal(1,"transfer mismatch");
        $display("PASS groups8x16 checked %0d results, flushed %0d",checked,dropped);
        $finish;
    end
    initial begin #40000; $fatal(1,"grouped dot watchdog"); end
endmodule
