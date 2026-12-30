module tb_p4_feature_lookup;
    bit clk=0; always #5 clk=~clk;
    logic rst=1,load_valid=0,load_ready,qry_valid=0,qry_ready,out_valid,out_ready=1;
    logic [5:0] load_bank,qry_bank;
    logic [7:0] load_addr,qry_addr;
    logic [127:0] load_word,out_word;
    logic [15:0] qry_tag,out_tag;
    compute_top dut(.*);
    logic [127:0] table_ref[16384];
    typedef struct packed {int issued; logic[143:0] word;} tx;
    tx q[$];
    int cycle,checked,writes,dropped,stalls,peak;
    bit fire,blocked,steady;
    logic [143:0] previous;
    always @(posedge clk) begin
        tx item;
        cycle++;fire=qry_valid && qry_ready && !rst;
        if(rst)begin
            if(out_valid || qry_ready || load_ready)$fatal(1,"reset protocol");
            dropped+=q.size();q.delete();blocked=0;
        end else begin
            if(blocked && (!out_valid || {out_tag,out_word}!==previous))$fatal(1,"unstable response");
            blocked=out_valid && !out_ready;
            if(blocked)stalls++;
            previous={out_tag,out_word};
            if(out_valid && out_ready)begin
                if(!q.size())$fatal(1,"duplicate reply");
                item=q.pop_front();
                if(previous!==item.word)$fatal(1,"wrong result %h want %h got %h",item.word[143:128],item.word,previous);
                if(steady && cycle-item.issued!=7)$fatal(1,"latency");
                checked++;
            end
            if(load_valid)begin
                if(!load_ready || qry_ready || q.size())$fatal(1,"load priority");
                table_ref[{load_bank,load_addr}]=load_word;writes++;
            end
            if(fire)begin
                q.push_back('{issued:cycle,word:{qry_tag,table_ref[{qry_bank,qry_addr}]}});
            end
            if(q.size()>16)$fatal(1,"excess reservations");
            if(q.size()>peak)peak=q.size();
        end
    end
    task automatic drain;
        out_ready=1;
        while(qry_valid&&!fire) @(negedge clk);
        qry_valid=0;repeat(24)@(negedge clk);
        if(q.size()!=0)$fatal(1,"dropped reply");
    endtask
    task automatic scan;
        steady=1;out_ready=1;
        for(int i=0;i<16384;i++)begin
            qry_valid=1;{qry_bank,qry_addr}=14'(i*9097);qry_tag=16'(i+211);
            @(negedge clk);if(!fire)$fatal(1,"full rate");
        end
        drain();steady=0;
    endtask
    initial begin
        repeat(5)@(negedge clk);rst=0;
        for(int i=0;i<16384;i++)begin
            load_valid=1;{load_bank,load_addr}=14'(i);load_word={$urandom,$urandom,$urandom,$urandom};
            @(negedge clk);
        end
        // Consecutive writes and an immediate read of the same word.
        qry_valid=1;qry_bank=34;qry_addr=150;qry_tag=511;
        repeat(4)begin load_bank=34;load_addr=150;load_word={$urandom,$urandom,$urandom,$urandom};@(negedge clk);end
        load_valid=0;@(negedge clk);drain();
        scan();
        for(int i=0;i<2600;i++)begin
            if(!qry_valid||fire)begin
                qry_valid=i%7!=0;{qry_bank,qry_addr}=14'($urandom);qry_tag=16'($urandom);
            end
            out_ready=i%127>50 && i%5!=0;@(negedge clk);
        end
        drain();
        load_valid=1;load_addr=0;load_bank=0;load_word='1;@(negedge clk);
        load_valid=0;rst=1;@(negedge clk);rst=0;
        qry_valid=1;out_ready=0;
        for(int i=0;i<24;i++)begin
            if(i==0||fire)begin qry_tag=16'(i);{qry_bank,qry_addr}=14'(i);end
            @(negedge clk);
        end
        if(!out_valid || peak!=16)$fatal(1,"failed to fill");
        rst=1;qry_valid=0;repeat(3)@(negedge clk);rst=0;
        scan();
        if(checked<32769 || dropped!=16 || stalls<100)$fatal(1,"coverage");
        $display("PASS feature table writes=%d replies=%d stalled=%d dropped=%d peak=%d latency=7",writes,checked,stalls,dropped,peak);
        $finish;
    end
    initial begin #900000;$fatal(1,"timeout");end
endmodule
