`timescale 1ns/1ps
module tb_p2_gru_1024;
    bit clk=0;
    always #5 clk=~clk;
    logic rst, cmd_valid, cmd_ready;
    logic [31:0] cmd_payload;
    logic load_ctrl_valid, load_ctrl_ready, load_data_valid, load_data_ready;
    logic [31:0] load_ctrl_payload;
    logic [511:0] load_data_payload;
    logic result_req_valid, result_req_ready, result_rsp_valid, result_rsp_ready;
    logic [15:0] result_req_payload;
    logic [63:0] result_rsp_payload;
    logic [2:0] busy, done, error;
    b0002_06_gru_top dut (.*);

    longint expected [3][96];
    integer checked=0, loads=0;
    // Host oracle uses accepted 16-bit operands and accumulates all 1,024
    // products in a wide software sum. No internal design signals are probed.
    function automatic integer sample(input int e,k);
        case (e)
            0: return (k%2 == 0) ? -32768 : 32767;
            1: return int'($signed(16'((k*23117+6081) ^ (k*k*31))));
            default: return -32768;
        endcase
    endfunction
    function automatic integer weight(input int e,r,k);
        case (r)
            0: return -32768;
            1: return 32767;
            2: return (k==1023) ? -32123 : 0;
            3: return (k==0) ? 31321 : 0;
            4: return 0;
            default: return int'($signed(16'(((e+1)*13933+r*31241+k*9973) ^ (k*r*137))));
        endcase
    endfunction
    task automatic reset_now;
        @(negedge clk);
        rst=1; load_ctrl_valid=0; load_data_valid=0; cmd_valid=0;
        result_req_valid=0; result_rsp_ready=0;
        repeat (2) @(negedge clk);
        if (busy!==0 || done!==0 || error!==0 || result_rsp_valid!==0)
            $fatal(1,"reset failed to flush status");
        rst=0;
    endtask
    task automatic write_word(input bit matrix,input int e,r,w);
        longint a,b,total;
        @(negedge clk);
        load_ctrl_payload={15'b0,6'(w),7'(r),1'b0,matrix,2'(e)};
        load_data_payload={256'h3ca5a153b20faa250fcaa34b5001beea2f03a87eeec180be5200ff7f283e1a35,256'b0};
        total=0;
        for (int i=0;i<16;i++) begin
            a=64'(sample(e,16*w+i));
            b=64'(weight(e,r,16*w+i));
            load_data_payload[16*i+:16]=matrix ? b[15:0] : a[15:0];
            total+=a*b;
        end
        load_ctrl_valid=1; load_data_valid=1;
        @(posedge clk);
        if (!load_ctrl_ready || !load_data_ready) $fatal(1,"legal load not accepted");
        if (matrix) expected[e][r]+=total;
        loads++;
    endtask
    task automatic start(input logic [2:0] mask,clear);
        @(negedge clk);
        load_ctrl_valid=0; load_data_valid=0;
        cmd_valid=1; cmd_payload={18'b0,clear,mask,8'h01};
        @(posedge clk);
        if (!cmd_ready) $fatal(1,"start not accepted");
        @(negedge clk);
        cmd_valid=0;
        if ((busy&mask)!==mask || (done&mask)!==0) $fatal(1,"concurrent start");
    endtask
    task automatic await_done(input logic [2:0] mask);
        int edges;
        edges=0;
        while ((done&mask)!=mask && edges<70) begin
            if ((busy&mask)!==mask) $fatal(1,"early idle");
            @(negedge clk);
            edges++;
        end
        if ((done&mask)!==mask || (busy&mask)!==0 || error!=0)
            $fatal(1,"compute exceeded bound or status error, busy=%b done=%b err=%b",busy,done,error);
    endtask

    task automatic check_row(input int e,r,factor,stall,input bit restart);
        longint wanted;
        logic [63:0] held;
        wanted=expected[e][r]*factor;
        @(negedge clk);
        result_req_valid=1; result_req_payload={7'b0,7'(r),2'(e)};
        result_rsp_ready=(stall==0);
        if (restart) begin
            cmd_valid=1;
            cmd_payload={18'b0,3'b001,3'b101,8'h01};
        end
        @(posedge clk);
        if (!result_req_ready || (restart && !cmd_ready)) $fatal(1,"read/start not accepted");
        @(negedge clk);
        result_req_valid=0; cmd_valid=0;
        if (!result_rsp_valid || result_rsp_payload!==wanted || result_req_ready)
            $fatal(1,"response e=%0d r=%0d got=%0d expected=%0d valid=%b",e,r,$signed(result_rsp_payload),wanted,result_rsp_valid);
        held=result_rsp_payload;
        repeat (stall) begin
            @(negedge clk);
            if (!result_rsp_valid || result_rsp_payload!==held || result_req_ready)
                $fatal(1,"stalled reply changed");
        end
        result_rsp_ready=1;
        @(posedge clk);
        if (!result_rsp_valid || result_rsp_payload!==wanted) $fatal(1,"transfer mismatch");
        checked++;
    endtask

    initial begin
        rst=1; cmd_payload=0; cmd_valid=0;
        load_ctrl_valid=0; load_data_valid=0; load_ctrl_payload=0; load_data_payload=0;
        result_req_valid=0; result_rsp_ready=0; result_req_payload=0;
        reset_now();
        // Hold a command without its data, then present the first complete pair.
        load_ctrl_valid=1; load_ctrl_payload=0;
        @(posedge clk);
        if (load_ctrl_ready || load_data_ready) $fatal(1,"unpaired control consumed");
        for (int e=0;e<3;e++) begin
            for (int w=0;w<64;w++) write_word(0,e,0,w);
            for (int r=0;r<96;r++) begin
                expected[e][r]=0;
                for (int w=0;w<64;w++) write_word(1,e,r,w);
            end
        end
        if (loads!=18624) $fatal(1,"load count");
        start(3'b111,3'b111);
        repeat (22) @(negedge clk);
        if (result_req_ready || done!=0) $fatal(1,"early read");
        reset_now();
        // Reset aborts the pipeline but all 291 unreset operand banks retain data.
        start(3'b111,3'b111);
        await_done(3'b111);
        for (int r=0;r<96;r++)
            for (int e=0;e<3;e++) check_row(e,r,1,(e+r)%4,0);
        // Sample the old result while restarting 0 and 2. Only 0 clears.
        check_row(2,95,1,10,1);
        @(negedge clk);
        if (busy!=3'b101 || done!=3'b010) $fatal(1,"partial launch changed wrong engines");
        check_row(1,77,1,3,0);
        @(negedge clk);
        await_done(3'b101);
        for (int e=0;e<3;e++)
            for (int r=95;r>=0;r--) check_row(e,r,(e==2)?2:1,r%2,0);
        @(negedge clk);
        result_req_payload=0; result_req_valid=1; result_rsp_ready=0;
        @(posedge clk);
        if (!result_req_ready) $fatal(1,"blocked-reset request");
        @(negedge clk); result_req_valid=0;
        if (!result_rsp_valid || error!=0) $fatal(1,"missing final reply or sticky error");
        reset_now();
        repeat (5) @(negedge clk);
        if (result_rsp_valid || done!=0 || error!=0 || busy!=0) $fatal(1,"ghost status");
        $display("PASS GRU1024 %0d accepted vector/weight words, %0d checked responses",loads,checked);
        $finish;
    end
    initial begin #300000; $fatal(1,"GRU watchdog"); end
endmodule
