module tb_p2_ternary128;
    bit clk=0, rst=1;
    always #5 clk=~clk;
    logic cfg_valid, cfg_ready, cfg_enable, in_valid,in_ready,out_valid,out_ready,out_hit;
    logic [6:0] cfg_index;
    logic [63:0] cfg_key,cfg_mask,in_key;
    logic [15:0] cfg_action,in_tag,out_action,out_tag;
    logic [7:0] out_index;
    compute_top dut(.*);
    logic en [0:127];
    logic [63:0] val [0:127], msk [0:127];
    logic [15:0] act [0:127];
    logic [40:0] expected [0:8191], prev_data;
    int cycles[0:8191];
    int rd=0,wr=0,tick=0,answered=0,loads=0,stall_cycles=0,ready_latency=0;
    bit held=0,last_acc=0,last_cfg=0,check_bound=0;

    function automatic logic [40:0] lookup(input logic [63:0] key, input logic [15:0] tag);
        int n;
        lookup={tag,1'b0,8'hff,16'd0};
        for(n=127;n>=0;n--)
            if(en[n]&&((key&msk[n])==(val[n]&msk[n])))
                lookup={tag,1'b1,8'(n),act[n]};
    endfunction

    task automatic step;
        logic [40:0] current;
        #1;
        tick++;
        if(tick>12000) $fatal(1,"timeout");
        current={out_tag,out_hit,out_index,out_action};
        last_acc=in_valid&&in_ready;
        last_cfg=cfg_valid&&cfg_ready;
        if(rst) begin
            if(out_valid || last_acc || last_cfg) $fatal(1,"transaction in reset");
            rd=0;wr=0;held=0;
            for(int i=0;i<128;i++) en[i]=0;
        end else begin
            if(held && (!out_valid || current!==prev_data)) $fatal(1,"stalled output changed");
            if(cfg_ready && wr!=rd) $fatal(1,"early configuration");
            if(cfg_valid && last_acc) $fatal(1,"configuration priority");
            if(out_valid && (rd>=wr || current!==expected[rd]))
                $fatal(1,"reply %0d got %h expected %h",rd,current,expected[rd]);
            if(check_bound && (rd<wr) && tick-cycles[rd]>16) $fatal(1,"latency");
            if(out_valid && out_ready) begin
                if(check_bound && tick-cycles[rd]>ready_latency) ready_latency=tick-cycles[rd];
                rd++;answered++;
            end
            held=out_valid&&!out_ready;
            if(held) stall_cycles++;
            prev_data=current;
            if(last_cfg) begin
                en[cfg_index]=cfg_enable;
                val[cfg_index]=cfg_key;
                msk[cfg_index]=cfg_mask;
                act[cfg_index]=cfg_action;
                loads++;
            end
            if(last_acc) begin
                expected[wr]=lookup(in_key,in_tag);
                cycles[wr]=tick;
                wr++;
            end
        end
        @(negedge clk);
    endtask
    task automatic write_cfg(input int idx,input logic [63:0] k,m,input logic [15:0] a,input bit enable);
        cfg_valid=1;
        cfg_index=7'(idx);cfg_key=k;cfg_mask=m;cfg_action=a;cfg_enable=enable;
        do step(); while(!last_cfg);
        cfg_valid=0;
    endtask
    task automatic drain;
        in_valid=0;out_ready=1;
        while(rd<wr) step();
        repeat(3) step();
    endtask
    initial begin
        cfg_valid=0;in_valid=0;out_ready=1;
        repeat(3) step();
        rst=0;
        in_valid=1;in_key='1;in_tag=0;
        step(); drain();
        for(int j=0;j<128;j++) write_cfg(j,64'(j),'1,16'(j*113+1),1);
        check_bound=1;
        in_valid=1;
        for(int j=0;j<512;j++) begin
            in_key=64'(j%137);in_tag=16'(j);step();
            if(!last_acc) $fatal(1,"II != 1 at %0d",j);
        end
        drain();check_bound=0;
        write_cfg(127,0,0,16'hfeca,1);
        write_cfg(73,64'h0123_4567_89ab_cdef,64'hff00_0000_0000_00ff,16'h73,1);
        in_valid=1;in_key=64'h0100_0000_0000_00ef;in_tag=16'habc;
        step(); in_key=64'hfeed_aaaa_ffff_0000;in_tag=16'hdef;
        step();in_valid=0;out_ready=0;
        repeat(30) step();
        cfg_valid=1;cfg_index=0;cfg_enable=1;cfg_key=0;cfg_mask=0;cfg_action=16'h5555;
        in_valid=1;in_key=99;in_tag=16'h56;
        repeat(5) step();
        out_ready=1;
        do step(); while(!last_cfg);
        cfg_valid=0;
        do step(); while(!last_acc);
        drain();
        write_cfg(0,0,0,0,0);
        for(int j=0;j<128;j++)
            write_cfg(j,{$urandom,$urandom},64'($urandom & 32'hff),16'($urandom),1'($urandom));
        for(int j=0;j<2400;j++) begin
            if(!in_valid||last_acc) begin
                in_valid=$urandom_range(0,4)>0;
                in_key={$urandom,$urandom};in_tag=16'(j);
            end
            out_ready=(j%73)>22&&$urandom_range(0,2)>0;
            step();
        end
        out_ready=1;
        while(in_valid && !last_acc) step();
        drain();
        out_ready=0;in_valid=1;
        repeat(17) step();
        rst=1;step();rst=0;
        in_key=123;in_tag=16'h1234;out_ready=1;
        step();drain();
        if(answered<1100||stall_cycles<200) $fatal(1,"coverage");
        $display("PASS ternary replies=%0d configs=%0d stalls=%0d ready_latency=%0d II=1 reset=checked",answered,loads,stall_cycles,ready_latency);
        $finish;
    end
endmodule
