`timescale 1ns/1ps
module tb_p3_sort;
    logic clk=0,rst=1,in_valid=0,in_ready,out_valid,out_ready=0;
    logic [511:0] in_keys,in_payloads,out_keys,out_payloads;
    logic [15:0] in_tag,out_tag;
    compute_top dut(.*);
    always #5 clk=~clk;
    typedef struct packed {logic [1039:0] data;int issued;} entry_t;
    entry_t q[$];
    int n=0,count=0,abort_count=0,prev=0,max_lat=0;
    bit stalled,fire,steady;
    logic [1039:0] held;
    always @(posedge clk)begin
        entry_t t;
        logic [15:0] keys[32],payloads[32],key,payload;
        int j;
        n++;fire=!rst && in_valid && in_ready;
        if(rst)begin
            if(out_valid)$fatal(1,"valid during reset");
            abort_count+=q.size();q.delete();prev=0;stalled=0;
        end else begin
            if(stalled && (!out_valid || held!=={out_tag,out_keys,out_payloads}))$fatal(1,"unstable");
            held={out_tag,out_keys,out_payloads};stalled=out_valid && !out_ready;
            if(out_valid && out_ready)begin
                if(!q.size())$fatal(1,"duplicate");
                t=q.pop_front();
                if(t.data!==held)$fatal(1,"wrong record order %d",n);
                if(steady)begin
                    if(n-t.issued>32 || (prev!=0 && n-prev!=1))$fatal(1,"latency");
                    if(n-t.issued>max_lat)max_lat=n-t.issued;
                end
                prev=n;count++;
            end
            if(fire)begin
                t.issued=n;t.data[1039:1024]=in_tag;
                // Stable insertion sort, no dependence on the network schedule.
                for(int i=0;i<32;i++)begin
                    key=in_keys[i*16+:16];payload=in_payloads[i*16+:16];j=i;
                    while(j>0 && keys[j-1]>key)begin
                        keys[j]=keys[j-1];payloads[j]=payloads[j-1];j--;
                    end
                    keys[j]=key;payloads[j]=payload;
                end
                for(int i=0;i<32;i++)begin
                    t.data[512+i*16+:16]=keys[i];t.data[i*16+:16]=payloads[i];
                end
                q.push_back(t);
            end
        end
    end
    task automatic drive(input int k);
        in_tag=16'(k*47);
        for(int i=0;i<32;i++)begin
            case(k%6)
                0:in_keys[16*i+:16]=16'hffff;
                1:in_keys[16*i+:16]=16'(31-i);
                2:in_keys[16*i+:16]=16'(i);
                3:in_keys[16*i+:16]=16'($urandom%5);
                default:in_keys[16*i+:16]=16'($urandom);
            endcase
            in_payloads[16*i+:16]=16'($urandom);
        end
    endtask
    initial begin
        repeat(3)@(negedge clk);rst=0;out_ready=1;steady=1;
        repeat(220)begin in_valid=1;drive(n);@(negedge clk);if(!fire)$fatal(1,"full rate");end
        in_valid=0;repeat(35)@(negedge clk);if(count!=220)$fatal(1,"first drain");steady=0;
        repeat(940)begin
            if(!in_valid||fire)begin drive(n);in_valid=(n%7!=4);end
            out_ready=(n%163>=85 && n%9!=0);@(negedge clk);
        end
        out_ready=1;while(in_valid && !fire)@(negedge clk);in_valid=0;
        repeat(105)@(negedge clk);if(q.size())$fatal(1,"drain");
        out_ready=0;
        repeat(96)begin if(!in_valid||fire)begin drive(n);in_valid=1;end @(negedge clk);end
        if(!out_valid||q.size()<4)$fatal(1,"no pending reset");
        rst=1;in_valid=0;repeat(2)@(negedge clk);rst=0;steady=1;out_ready=1;
        repeat(90)begin in_valid=1;drive(n);@(negedge clk);if(!fire)$fatal(1,"full rate");end
        in_valid=0;repeat(40)@(negedge clk);
        if(q.size())$fatal(1,"missing");
        $display("PASS stable sort checked=%0d records=%0d max_ready_latency=%0d aborted=%0d",count,count*32,max_lat,abort_count);$finish;
    end
    initial begin #30000;$fatal(1,"timeout");end
endmodule
