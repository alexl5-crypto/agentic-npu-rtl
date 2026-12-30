`timescale 1ns/1ps
module tb_p3_trellis;
    logic clk=0,rst=1,start_valid=0,start_ready,busy,in_valid=0,in_ready,out_valid,out_ready=0;
    logic [1535:0] start_metrics,out_metrics;
    logic [1023:0] in_costs;
    logic [63:0] out_decisions;
    logic [5:0] out_step;
    logic [15:0] job_tag,out_job_tag;
    always #5 clk=~clk;
    compute_top dut(.*);
    typedef struct packed {logic[1621:0] data;int issued;} item_t;
    item_t q[$];
    int m[64],n=0,steps=0,responses=0,prev=0,jobs=0,max_lat=0,aborts=0;
    bit active,stalled,steady,fire;
    logic [15:0] active_tag;
    logic [1621:0] saved;
    always @(posedge clk)begin
        item_t t;
        int a,b,nextval[64];
        n++;fire=in_valid&&in_ready&&!rst;
        if(rst)begin
            if(out_valid||busy)$fatal(1,"reset");
            if(active)aborts++;
            active=0;stalled=0;q.delete();steps=0;prev=0;
        end else begin
            if(active!=busy || (busy&&start_ready))$fatal(1,"busy");
            if(stalled && (!out_valid||saved!=={out_job_tag,out_step,out_decisions,out_metrics}))$fatal(1,"stall");
            saved={out_job_tag,out_step,out_decisions,out_metrics};stalled=out_valid&&!out_ready;
            if(out_valid && out_ready)begin
                if(q.size()==0)$fatal(1,"extra beat");
                t=q.pop_front();
                if(saved!==t.data)$fatal(1,"step %d decision %h expected %h",out_step,out_decisions,t.data[1599:1536]);
                if(steady && (n-t.issued>16 || (prev!=0 && prev+1!=n)))$fatal(1,"rate");
                if(steady && n-t.issued>max_lat)max_lat=n-t.issued;
                prev=n;responses++;
                if(out_step==63)begin active=0;jobs++;end
            end
            if(start_valid&&start_ready)begin
                active=1;steps=0;active_tag=job_tag;prev=0;
                for(int i=0;i<64;i++)m[i]=int'(start_metrics[i*24+:24]);
            end
            if(fire)begin
                if(!active || steps>=64)$fatal(1,"unexpected step");
                t.issued=n;t.data[1621:1600]={active_tag,steps[5:0]};
                for(int i=0;i<64;i++)begin
                    a=m[i/2]+int'(in_costs[i*16+:8]);
                    b=m[i/2+32]+int'(in_costs[i*16+8+:8]);
                    if(a>16777215)a=16777215;
                    if(b>16777215)b=16777215;
                    nextval[i]=(a<=b)?a:b;
                    t.data[1536+i]=(b<a);t.data[i*24+:24]=nextval[i][23:0];
                end
                for(int i=0;i<64;i++)m[i]=nextval[i];
                q.push_back(t);steps++;
            end
        end
    end
    task automatic run_job(input int id,input bit backpressure,input bit abort_mid);
        int i;
        steady=!backpressure;out_ready=!backpressure;
        while(!start_ready)@(negedge clk);
        job_tag=16'(id*303);
        for(int j=0;j<64;j++)begin
            case(id%5)
            0:start_metrics[j*24+:24]=0;
            1:start_metrics[j*24+:24]=24'hfffffe;
            2:start_metrics[j*24+:24]=24'hffffff-24'($urandom_range(1200));
            3:start_metrics[j*24+:24]=(j<32)?24'hffffff:24'hfffffe;
            default:start_metrics[j*24+:24]=24'($urandom);
            endcase
        end
        start_valid=1;@(negedge clk);start_valid=0;
        for(i=0;i<64;i++)begin
            if(backpressure&&i%7==2)begin in_valid=0;@(negedge clk);end
            in_valid=1;
            for(int j=0;j<32;j++)in_costs[32*j+:32]=id==0?0:((i==0 && id%5==3)?32'h01010101:$urandom);
            do begin
                out_ready=!backpressure || (n%47>21 && n%5!=0);
                @(negedge clk);
                if(steady && !fire)$fatal(1,"stall with ready");
            end while(!fire);
            if(abort_mid && i==29)begin
                in_valid=0;out_ready=0;repeat(5)@(negedge clk);
                if(!out_valid)$fatal(1,"abort coverage");
                rst=1;repeat(2)@(negedge clk);rst=0;return;
            end
        end
        in_valid=0;
        if(backpressure)begin out_ready=0;repeat(19)@(negedge clk);if(!busy)$fatal(1,"early retirement");end
        out_ready=1;while(busy)@(negedge clk);
        if(q.size()!=0)$fatal(1,"drain");
    endtask
    initial begin
        repeat(3)@(negedge clk);rst=0;
        for(int i=0;i<25;i++)run_job(i,i>=8,i==11 || i==20);
        if(jobs!=23 || aborts!=2)$fatal(1,"jobs");
        $display("PASS trellis jobs=%0d responses=%0d aborted=%0d max_ready_latency=%0d",jobs,responses,aborts,max_lat);$finish;
    end
    initial begin #120000;$fatal(1,"timeout");end
endmodule
