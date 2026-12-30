`timescale 1ns/1ps
module tb_p3_crc;
    logic clk=0,rst=1,in_valid=0,in_ready,in_last,out_valid,out_ready=0;
    logic [511:0] in_data;
    logic [15:0] in_tag,out_tag;
    logic [31:0] out_crc;
    compute_top dut(.*);
    always #5 clk=~clk;
    typedef struct packed {logic[47:0] word; int issued;} entry_t;
    entry_t q[$];
    logic [31:0] crc;
    bit fire, stalled, single_rate, ready_mode;
    logic [47:0] held;
    int n=0,beats=0,results=0,prev=0,aborts=0,latency=0;
    always @(posedge clk)begin
        entry_t t;
        bit feedback;
        n++;fire=!rst&&in_valid&&in_ready;
        if(rst)begin
            if(out_valid)$fatal(1,"reset");prev=0;crc='1;stalled=0;aborts+=q.size();q.delete();
        end else begin
            if(stalled && (!out_valid||held!=={out_tag,out_crc}))$fatal(1,"stall");
            held={out_tag,out_crc};stalled=out_valid&&!out_ready;
            if(out_valid&&out_ready)begin
                if(q.size()==0)$fatal(1,"unexpected");t=q.pop_front();
                if(t.word!==held)$fatal(1,"CRC %h expected %h",held,t.word);
                if(ready_mode && n-t.issued>16)$fatal(1,"latency");
                if(ready_mode && n-t.issued>latency)latency=n-t.issued;
                if(single_rate && prev!=0 && prev+1!=n)$fatal(1,"rate");
                results++;prev=n;
            end
            if(fire)begin
                beats++;
                for(int i=0;i<512;i++)begin
                    feedback=crc[0]^in_data[i];
                    crc=crc>>1;
                    if(feedback)crc=crc^32'hedb88320;
                end
                if(in_last)begin
                    q.push_back('{word:{in_tag,~crc},issued:n});
                    crc='1;
                end
            end
        end
    end
    task automatic packet(input int id,input int len,input bit randomize_flow);
        for(int beat=0;beat<len;beat++)begin
            if(randomize_flow && $urandom_range(3)==0)begin
                in_valid=0;out_ready=$urandom_range(1)!=0;@(negedge clk);
            end
            in_valid=1;in_last=beat==len-1;in_tag=16'(id*257);
            for(int j=0;j<16;j++)in_data[32*j+:32]=(id==0)?0:((id==1)?'1:$urandom);
            do begin
                if(randomize_flow)out_ready=n%107>53 && n%7!=0;
                @(negedge clk);
                if(ready_mode&&!fire)$fatal(1,"input bubble");
            end while(!fire);
        end
    endtask
    initial begin
        repeat(3)@(negedge clk);rst=0;single_rate=1;ready_mode=1;out_ready=1;
        for(int j=0;j<180;j++)packet(j,1,0);
        in_valid=0;repeat(18)@(negedge clk);if(results!=180)$fatal(1,"lost");
        single_rate=0;
        for(int j=1;j<=32;j++)packet(220+j,1+j%16,0);
        in_valid=0;repeat(18)@(negedge clk);ready_mode=0;
        for(int j=1;j<=350;j++)packet(400+j,(j%5==0)?16:(1+j%6),1);
        out_ready=1;in_valid=0;repeat(40)@(negedge clk);
        if(q.size()!=0)$fatal(1,"drain");
        out_ready=0;repeat(10)packet(n,1,0);
        in_valid=1;in_last=0;in_tag=5;in_data='1;repeat(3)@(negedge clk);
        if(!out_valid || !fire)$fatal(1,"coverage");
        rst=1;in_valid=0;repeat(2)@(negedge clk);rst=0;out_ready=1;ready_mode=1;
        for(int j=0;j<25;j++)packet(j,1+j%16,0);
        in_valid=0;repeat(20)@(negedge clk);
        if(q.size()!=0 || results!=587)$fatal(1,"end");
        $display("PASS CRC beats=%0d packets=%0d max_ready_latency=%0d aborted=%0d",beats,results,latency,aborts);$finish;
    end
    initial begin #150000;$fatal(1,"timeout");end
endmodule
