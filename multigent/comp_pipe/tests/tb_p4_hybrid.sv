// Full-size public-interface oracle. No internal signal is used to predict data.
module tb_p4_hybrid;
    bit clk=0;
    always #5 clk=~clk;
    logic rst=1, load_cmd_valid=0,load_data_valid=0,start_cmd_valid=0,read_req_valid=0,read_rsp_ready=0;
    logic load_cmd_ready,load_data_ready,start_cmd_ready,read_req_ready,read_rsp_valid;
    logic [63:0] load_cmd_payload=0,start_cmd_payload=0,read_req_payload=0,read_rsp_payload;
    logic [511:0] load_data_payload=0;
    logic [2:0] busy_vec,done_vec,error_vec;
    b0002_10_hybrid_top dut(.*);
    int replies=0,stalls=0,loads=0;
    function automatic int a(input int e,r,k);
        if(r==0) return -32768;
        if(r==31) return k==95 ? (e==1 ? 32767:-32768) : 0;
        if(r==1) return k==0 ? 444 : 0;
        return int'($signed(16'(e*4347+r*237+k*5393+7)));
    endfunction
    function automatic int b(input int e,k,c);
        if(c==0) return e==1 ? 32767:-32768;
        if(c==47) return k==95 ? -32768:0;
        if(c==32) return k==0 ? -780:0;
        return int'($signed(16'(e*5383+k*509+c*1433+131)));
    endfunction
    function automatic int x(input int k);
        if(k==0) return -32768;
        if(k==1023) return 32767;
        return int'($signed(16'(k*3517+441)));
    endfunction
    function automatic int w(input int r,k);
        if(r==0) return k==0 ? -32768:0;
        if(r==127) return k==1023 ? -32768:0;
        if(r==1) return x(k);
        return int'($signed(16'(r*4305+k*7521+71)));
    endfunction
    function automatic longint gold_m(input int e,r,c);
        longint sum;
        sum=0;
        for(int k=0;k<96;k++) sum+=longint'(a(e,r,k))*longint'(b(e,k,c));
        return sum;
    endfunction
    function automatic longint gold_v(input int r);
        longint sum;
        sum=0;
        for(int k=0;k<1024;k++) sum+=longint'(w(r,k))*longint'(x(k));
        return sum;
    endfunction
    task automatic load(input int e,operand,group_num,addr);
        load_cmd_payload=0;
        load_cmd_payload[0]=(e==2);
        load_cmd_payload[2:1]=(e==2)?2'd0:2'(e);
        load_cmd_payload[3]=operand[0];
        load_cmd_payload[11:5]=7'(group_num);
        load_cmd_payload[22:12]=11'(addr);
        load_data_payload='1;
        if(e<2) begin
            for(int j=0;j<32;j++)
                load_data_payload[j*16+:16]=16'(operand==0 ? a(e,group_num*32+j,addr) : b(e,addr,group_num*32+j));
        end else begin
            for(int j=0;j<8;j++)
                load_data_payload[j*16+:16]=16'(operand==0 ? w(group_num,addr*8+j) : x(addr*8+j));
        end
        load_cmd_valid=1;load_data_valid=1;
        #1;
        if(!load_cmd_ready || !load_data_ready) $fatal(1,"load blocked %d",e);
        @(negedge clk);loads++;
        load_cmd_valid=0;load_data_valid=0;
    endtask
    task automatic prep_start(input logic [2:0] sel,fresh);
        start_cmd_payload='0;
        start_cmd_payload[2:0]=sel;
        start_cmd_payload[7:5]=fresh;
        start_cmd_valid=1;
        #1;
        if(!start_cmd_ready) $fatal(1,"start refused");
    endtask
    task automatic started(input logic [2:0] sel);
        start_cmd_valid=0;start_cmd_payload=0;
        if(busy_vec!==sel || done_vec!==0 || error_vec!==0) $fatal(1,"launch state");
    endtask
    task automatic launch(input logic [2:0] sel,fresh);
        prep_start(sel,fresh);
        @(negedge clk);
        started(sel);
    endtask
    task automatic drain(input logic [2:0] sel,input int elapsed);
        logic [2:0] want_busy,want_done;
        for(int t=elapsed;t<=184;t++) begin
            want_busy={sel[2] && t<136,sel[1] && t<184,sel[0] && t<184};
            want_done={sel[2] && t==136,sel[1] && t==184,sel[0] && t==184};
            if(busy_vec!==want_busy || done_vec!==want_done || error_vec!==0)
                $fatal(1,"status %0d got b=%b d=%b err=%b expected b=%b d=%b",t,busy_vec,done_vec,error_vec,want_busy,want_done);
            if(t<184) @(negedge clk);
        end
    endtask
    task automatic issue(input int e,op,r,c);
        read_req_valid=1;
        read_req_payload=0;
        read_req_payload[0]=(e==2);
        read_req_payload[2:1]=(e==2)?2'd0:2'(e);
        read_req_payload[4:3]=2'(op);
        read_req_payload[11:5]=7'(r);
        read_req_payload[18:12]=7'(c);
        #1;
        if(!read_req_ready || read_rsp_valid) $fatal(1,"reserved read slot");
        @(negedge clk);
        read_req_valid=0;read_req_payload='1;
    endtask
    task automatic check(input longint expected,input int latency,delay);
        logic [63:0] target;
        target={1'b0,expected[62:0]};
        repeat(latency) begin
            if(read_rsp_valid || read_req_ready) $fatal(1,"early reply at read %d",replies);
            @(negedge clk);
        end
        repeat(delay) begin
            if(!read_rsp_valid || read_req_ready || read_rsp_payload!==target)
                $fatal(1,"stalled reply wrong #%0d got %h expected %h",replies,read_rsp_payload,target);
            @(negedge clk);stalls++;
        end
        if(!read_rsp_valid || read_req_ready || read_rsp_payload!==target)
            $fatal(1,"result #%0d got %h valid %b expected %h",replies,read_rsp_payload,read_rsp_valid,target);
        read_rsp_ready=1;
        @(negedge clk);read_rsp_ready=0;
        if(read_rsp_valid || !read_req_ready) $fatal(1,"bad retirement");
        replies++;
    endtask
    task automatic read_m(input int e,r,c,copies);
        issue(e,0,r,c);
        check(gold_m(e,r,c)*longint'(copies),12,((r*48+c+e)%103==0)?5:0);
    endtask
    task automatic read_v(input int r,copies);
        issue(2,0,r,0);
        check(gold_v(r)*longint'(copies),8,(r%29==0)?4:0);
    endtask
    task automatic read_pair(input int op,r,s,copies);
        longint want;
        issue(2,op,r,s);
        want=op==1 ? gold_v(r)+gold_v(s) : gold_v(r)-gold_v(s);
        check(want*longint'(copies),9,6);
    endtask
    initial begin
        repeat(3) @(negedge clk);
        rst=0;
        // The command and data halves must be accepted on the same edge.
        load_cmd_valid=1;@(negedge clk);if(load_cmd_ready)$fatal(1,"command accepted alone");
        load_cmd_valid=0;load_data_valid=1;@(negedge clk);if(load_data_ready)$fatal(1,"data accepted alone");
        load_data_valid=0;
        for(int k=0;k<96;k++) begin
            for(int e=0;e<2;e++) begin
                load(e,0,0,k);load(e,1,0,k);load(e,1,1,k);
            end
        end
        for(int j=0;j<128;j++) begin
            for(int r=0;r<128;r++) load(2,0,r,j);
            if(j!=0)load(2,1,0,j);
        end
        // Load the first vector word for the first time on the launch edge.
        prep_start(7,7); load(2,1,0,0); started(7); drain(7,0);
        for(int r=0;r<32;r++)
            for(int c=0;c<48;c++)
                for(int e=0;e<2;e++) read_m(e,r,c,1);
        for(int r=0;r<128;r++)read_v(r,1);
        read_pair(1,1,127,1);read_pair(2,127,1,1);read_pair(2,67,67,1);
        // Retain both the left GEMM and GEMV, clear the right GEMM.
        launch(7,2); drain(7,0);
        for(int e=0;e<2;e++)begin
            read_m(e,0,0,2-e);read_m(e,31,47,2-e);read_m(e,1,32,2-e);
        end
        read_v(0,2);read_v(1,2);read_v(127,2);
        read_pair(1,1,0,2);read_pair(2,127,16,2);
        // Request concurrent with a fresh launch of another engine. The
        // vector reply remains held for longer than that full matrix job.
        prep_start(1,1);issue(2,1,0,127);started(1);
        check((gold_v(0)+gold_v(127))*64'sd2,9,188);
        if(busy_vec || error_vec)$fatal(1,"stalled reply blocked independent engine");
        read_m(0,31,47,1);
        launch(2,0);
        load(0,0,0,0);load(2,0,1,0);drain(2,2);
        read_m(1,1,32,2);
        // Abort a pending read, then abort a partially accumulated job.
        issue(0,0,31,47);repeat(4)@(negedge clk);
        rst=1;@(negedge clk);rst=0;
        repeat(15)begin
            if(busy_vec || error_vec || done_vec || read_rsp_valid)$fatal(1,"stale status after reset");
            @(negedge clk);
        end
        launch(7,7);repeat(43)@(negedge clk);
        rst=1;@(negedge clk);rst=0;
        launch(7,0);drain(7,0);
        read_m(0,0,0,1);read_m(1,31,47,1);read_v(0,1);read_v(127,1);read_pair(2,1,47,1);
        if(error_vec || busy_vec || done_vec)$fatal(1,"terminal state");
        $display("PASS hybrid loads=%0d replies=%0d stalls=%0d all 3200 outputs, pair add/sub, concurrent GEMM/GEMV compute 184/136 cycles, scalar reads 12/8/9, accumulation and abort",loads,replies,stalls);
        $finish;
    end
    initial begin #1100000; $fatal(1,"timeout");end
endmodule
