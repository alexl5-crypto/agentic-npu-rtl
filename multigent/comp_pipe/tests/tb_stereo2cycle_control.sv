module tb_stereo2cycle_control;
    localparam int K=64, RUN=163;
    logic rst=1;
    bit clk=0;
    always #5 clk=~clk;
    logic lv=0,ld=0,le,lb,lg,lr,ldr;
    logic [511:0] data;
    logic [$clog2(K)-1:0] lk;
    logic sv=0,sr;
    logic [1:0] mask,clear,busy,done;
    logic qv=0,qr,qe,rv,rr=0,error;
    logic [5:0] row,col;
    logic [63:0] reply;
    int reads=0, stalls=0;

    // Explicit port adapter for each archived interface.
    assign ldr=lr;
    b0001_04_stereo_top dut (
        .clk,.rst,.in_load_valid(lv),.out_load_ready(lr),.in_load_data(data),
        .in_load_engine(le),.in_load_operand(lb),.in_load_group(lg),.in_load_k_addr(lk),
        .in_start_valid(sv),.out_start_ready(sr),.in_start_mask(mask),.in_start_sum_clear_mask(clear),
        .in_resreq_valid(qv),.out_resreq_ready(qr),.in_resreq_engine(qe),
        .in_resreq_index(12'(row*56+col)),.out_resp_valid(rv),.in_resp_ready(rr),.out_resp_data(reply),
        .out_busy(busy),.out_done(done),.out_error_sticky(error));

    function automatic int av(input int e,r,k);
        if(r==0) return -32768;
        if(r==39) return k==K-1 ? (e==0 ? -32768:32767) : 0;
        if(r==31) return k==0 ? -71 : 0;
        return int'($signed(16'(r*3757+k*2647+e*751+404)));
    endfunction
    function automatic int bv(input int e,k,c);
        if(c==0) return e==0 ? -32768 : 32767;
        if(c==55) return k==K-1 ? -32768 : 0;
        if(c==32) return k==0 ? 97 : 0;
        return int'($signed(16'(c*4465+k*811+e*1093+4)));
    endfunction
    function automatic longint dot(input int e,r,c,copies);
        longint sum;
        sum=0;
        for(int j=0;j<K;j++)
            sum+=longint'(av(e,r,j))*longint'(bv(e,j,c));
        return sum*longint'(copies);
    endfunction
    task automatic load_beat(input int e,op,g,k);
        le=e[0];lb=op[0];lg=g[0];lk=$clog2(K)'(k);
        for(int i=0;i<32;i++)
            data[i*16+:16]=16'(op==0 ? av(e,i+32*g,k) : bv(e,k,i+32*g));
        lv=1;ld=1;
        #1;
        if(!lr || !ldr) $fatal(1,"load stalled");
        @(negedge clk);
        lv=0;ld=0;
    endtask
    task automatic start(input logic [1:0] m,clr);
        sv=1;mask=m;clear=clr;
        #1;
        if(!sr) $fatal(1,"idle launch refused");
        @(negedge clk);
        sv=0; mask=0; clear=0;
        if((busy&m)!==m || (done&m)!=0) $fatal(1,"start status");
    endtask
    task automatic wait_finish(input logic [1:0] m,input int count);
        for(int j=0;j<count;j++) begin
            if((busy&m)!==m || (done&m)!=0) $fatal(1,"early done phase %0d",j);
            @(negedge clk);
        end
        if((busy&m)!=0 || (done&m)!==m) $fatal(1,"late done");
    endtask
    task automatic request(input int e,r,c);
        qe=e[0];row=6'(r);col=6'(c);qv=1;
        #1;
        if(!qr) $fatal(1,"read refused");
        @(negedge clk);
        qv=0;
        qe=~qe;row=0;col=0;
    endtask
    task automatic check_reply(input int e,r,c,copies,delay);
        longint want;
        want=dot(e,r,c,copies);
        repeat(2) begin
            if(rv || qr) $fatal(1,"early valid or unreserved response");
            @(negedge clk);
        end
        repeat(delay) begin
            if(!rv || reply!==want || qr) $fatal(1,"bad stalled result or changed grant");
            @(negedge clk);
            stalls++;
        end
        if(!rv || reply!==want || qr)
            $fatal(1,"engine %0d [%0d,%0d] expected %0d got %0d",e,r,c,want,$signed(reply));
        rr=1;
        @(negedge clk);
        rr=0;
        if(rv) $fatal(1,"retired result held");
        reads++;
    endtask
    task automatic score(input int e,r,c,copies);
        request(e,r,c);
        check_reply(e,r,c,copies,((r*56+c+e)%199)==0 ? $urandom_range(1,9) : 0);
    endtask
    initial begin
        le=0;lb=0;lg=0;lk=0;data=0;mask=0;clear=0;qe=0;row=0;col=0;
        repeat(3) @(negedge clk);
        rst=0;
        
        // Alternate engines on consecutive beats. Every lane comes from
        // the software matrices. Inactive high lanes carry nonzero values.
        for(int k=0;k<K;k++)
            for(int g=0;g<2;g++)
                for(int op=0;op<2;op++)
                    for(int e=0;e<2;e++)
                        load_beat(e,op,g,k);
        data='1;lk=0;
        start(3,3);
        wait_finish(3,RUN);
        for(int r=0;r<40;r++)
            for(int c=0;c<56;c++)
                for(int e=0;e<2;e++) score(e,r,c,1);
        // Both engines compute again. Only the second starts fresh.
        start(3,2);wait_finish(3,RUN);
        for(int e=0;e<2;e++) begin
            score(e,0,0,e==0?2:1);
            score(e,31,32,e==0?2:1);
            score(e,39,55,e==0?2:1);
        end
        // A read accepted with a new start keeps its snapshot through
        // the full next job, even though that job clears the same PE.
        sv=1;mask=1;clear=1;
        request(0,0,0);
        sv=0;mask=0;clear=0;
        if(busy!==1 || done!==2) $fatal(1,"simultaneous request and start");
        check_reply(0,0,0,2,RUN+6);
        if(done!==3) $fatal(1,"reply stalled the array");
        score(0,0,0,1);
        // Accept a new load into the idle camera while its peer runs.
        start(2,0);
        load_beat(0,1,1,K-1);
        if(busy!==2 || done!==1) $fatal(1,"unrelated load disturbed selected head");
        wait_finish(2,RUN-1);
        score(1,39,55,2);
        if(error) $fatal(1,"unexpected error");
        request(1,3,4);
        rst=1;@(negedge clk);rst=0;
        repeat(2) begin
            if(rv || busy!=0 || done!=0 || error) $fatal(1,"reset failed");
            @(negedge clk);
        end
        start(3,3); repeat(35) @(negedge clk);
        rst=1; @(negedge clk);rst=0;
        start(3,0);wait_finish(3,RUN);
        score(0,39,55,1);score(1,0,0,1);
        if(error) $fatal(1,"error after reset");
        $display("PASS stereo K=%0d 4480 lanes, %0d replies, %0d stall cycles, %0d compute clocks, overlap, reset and accumulation",K,reads,stalls,RUN);
        $finish;
    end
    initial begin
        #800000;
        $fatal(1,"simulation timeout");
    end
endmodule
