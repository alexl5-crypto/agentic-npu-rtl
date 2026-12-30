`timescale 1ns/1ps
module tb_p3_beam1024;
    bit clk=0;
    always #5 clk=~clk;
    logic rst, read_rsp_valid, read_rsp_ready;
    logic [63:0] read_rsp_payload;
    logic load_ctrl_valid, load_ctrl_ready, load_data_valid,load_data_ready;
    logic [31:0] load_ctrl_payload, start_cmd_payload;
    logic [511:0] load_data_payload;
    logic start_cmd_valid,start_cmd_ready,read_cmd_valid,read_cmd_ready;
    logic [15:0] read_cmd_payload;
    logic [3:0] busy_vec,done_vec;
    logic error_flag;
    wire [3:0] busy=busy_vec, done=done_vec;
    wire fault=error_flag;
    wire ready=read_cmd_ready;
    b0002_08_beamforming_top dut (.*);
    localparam int WORDS=64, LATENCY=0;

    longint dot [4][64], previous [4][64], re [64], im [64];
    int loads=0, checks=0;
    // Compute the reference from every accepted 16-bit operand using
    // independent signed 64-bit arithmetic. The host duplicates Wr/Wi
    // across the corresponding real and imaginary projections.
    function automatic integer x(input int e,k);
        bit imag;
        imag=(e==1||e==2);
        if ((k%7)==0) return imag ? 32767 : -32768;
        return int'($signed(16'((k*31469+3289) ^ (k*k*17) ^ (imag?14319:0))));
    endfunction
    function automatic integer w(input int e,r,k);
        case (r)
            0: return e[0] ? 32767 : -32768;
            1: return -32768;
            2: return k==0 ? (e[0]?1:-32768) : 0;
            3: return k==WORDS*16-1 ? 32767 : 0;
            4: return 0;
            default: return int'($signed(16'((k*10321+r*19013) ^ (r*k*37) ^ (e[0]?51531:0))));
        endcase
    endfunction

    task automatic reset_job;
        @(negedge clk);
        rst=1; read_rsp_ready=0;
        load_ctrl_valid=0; load_data_valid=0; start_cmd_valid=0; read_cmd_valid=0;
        repeat (2) @(negedge clk);
        if (busy!==0 || done!==0 || fault!==0 || read_rsp_valid!==0) $fatal(1,"reset state");
        rst=0;
    endtask

    task automatic load_one(input bit vec,input int e,r,idx);
        logic [511:0] beat;
        longint a,b,expected;
        expected=0;
        beat='1;
        for (int j=0;j<16;j++) begin
            a=64'(x(e,idx*16+j));
            b=64'(w(e,r,idx*16+j));
            beat[j*16+:16]=vec ? a[15:0] : b[15:0];
            expected+=a*b;
        end
        @(negedge clk);
        load_ctrl_valid=1; load_data_valid=1;
        load_ctrl_payload={14'b0,6'(idx),1'b0,6'(r),vec,2'(e),2'b00};
        load_data_payload=beat;
        @(posedge clk);
        if (!load_ctrl_ready || !load_data_ready) $fatal(1,"load blocked");
        if (!vec) dot[e][r]+=expected;
        loads++;
    endtask

    task automatic launch(input logic [3:0] mask, input bit clr, reload);
        @(negedge clk);
        load_ctrl_valid=reload; load_data_valid=reload;
        start_cmd_payload={20'b0,mask,8'h01}; start_cmd_valid=1;
        @(posedge clk);
        if (!start_cmd_ready || (reload && !(load_ctrl_ready && load_data_ready))) $fatal(1,"start blocked");
        @(negedge clk);
        start_cmd_valid=0; load_ctrl_valid=0; load_data_valid=0;
        if ((busy&mask)!==mask || (done&mask)!==0) $fatal(1,"launch status");
    endtask

    task automatic wait_done(input logic [3:0] mask);
        int elapsed;
        elapsed=0;
        while ((done&mask)!=mask && elapsed<WORDS+7) begin
            if ((busy&mask)!==mask) $fatal(1,"early idle");
            @(negedge clk);
            elapsed++;
        end
        if ((done&mask)!==mask || (busy&mask)!==0 || fault) $fatal(1,"completion/schedule");
    endtask

    task automatic response(input int kind,e,r,stall,input bit restart);
        longint value;
        logic [63:0] expected;
        int waiting;
        value=kind==0 ? previous[e][r] : (kind==1 ? re[r] : im[r]);
        expected={5'b0,6'(r),2'(e),2'(kind),value[48:0]};
        @(negedge clk);
        read_rsp_ready=(stall==0);
        read_cmd_valid=1;
        read_cmd_payload={6'b0,6'(r),2'(e),2'(kind)};
        if (restart) begin start_cmd_valid=1; start_cmd_payload=32'h501; end
        waiting=0;
        @(posedge clk);
        while (!ready) begin
            if (kind==0 || waiting>=64 || restart) $fatal(1,"request blocked too long");
            waiting++;
            @(posedge clk);
        end
        if (restart && !start_cmd_ready) $fatal(1,"simultaneous restart blocked");
        @(negedge clk);
        read_cmd_valid=0; start_cmd_valid=0;
        repeat (LATENCY) begin
            if (read_rsp_valid || ready) $fatal(1,"early result or second outstanding read");
            @(negedge clk);
        end
        if (!read_rsp_valid || ready || read_rsp_payload!==expected)
            $fatal(1,"result kind=%0d engine=%0d row=%0d got=%h want=%h",kind,e,r,read_rsp_payload,expected);
        repeat (stall) begin
            @(negedge clk);
            if (!read_rsp_valid || read_rsp_payload!==expected || ready) $fatal(1,"stall stability");
        end
        read_rsp_ready=1;
        @(posedge clk);
        if (!read_rsp_valid || read_rsp_payload!==expected) $fatal(1,"retirement");
        checks++;
    endtask

    initial begin
        rst=1; read_rsp_ready=0;
        load_ctrl_valid=0;load_data_valid=0;start_cmd_valid=0;read_cmd_valid=0;
        load_ctrl_payload=0;load_data_payload=0;start_cmd_payload=0;read_cmd_payload=0;
        reset_job();
        load_ctrl_valid=1; load_ctrl_payload=32'h10;
        @(posedge clk);
        if (load_ctrl_ready) $fatal(1,"control accepted without data");
        for (int e=0;e<4;e++) begin
            for (int idx=0;idx<WORDS;idx++) load_one(1,e,0,idx);
            for (int r=0;r<64;r++) begin
                dot[e][r]=0;
                for (int idx=0;idx<WORDS;idx++) load_one(0,e,r,idx);
                previous[e][r]=dot[e][r];
            end
        end
        for (int r=0;r<64;r++) begin
            re[r]=dot[0][r]-dot[1][r];
            im[r]=dot[2][r]+dot[3][r];
        end
        if (loads!=4*65*WORDS) $fatal(1,"incomplete loads");
        launch(4'hf,1,0);
        repeat (15) @(negedge clk);
        reset_job();
        // Reuse the unreset banks. Repeat a word-zero write on the start
        // edge to test the posted-load forwarding corner.
        load_ctrl_payload=32'h10;
        for (int j=0;j<16;j++) load_data_payload[j*16+:16]=16'(x(0,j));
        launch(4'hf,1,1);
        wait_done(4'hf);
        response(1,0,63,2,0);
        for (int r=0;r<64;r++) begin
            for (int e=0;e<4;e++) response(0,e,r,(e+r)%4,0);
            response(1,0,r,r%2,0);
            response(2,0,r,2,0);
        end
        response(0,2,55,14,1);
        @(negedge clk);
        if (busy!==4'b0101 || done!==4'b1010) $fatal(1,"independent job status");
        response(0,1,11,1,0);
        @(negedge clk);
        wait_done(4'h5);
        // Batch 2 always clears the selected engines.
        for (int r=63;r>=0;r--) begin
            for (int e=0;e<4;e++) response(0,e,r,0,0);
            // Partial jobs retain both combined vectors from the full launch.
            response(1,0,r,1,0);
            response(2,0,r,0,0);
        end
        @(negedge clk);
        if (fault || read_rsp_valid || done!==4'hf) $fatal(1,"unexpected status");
        read_rsp_ready=0;
        read_cmd_payload=0; read_cmd_valid=1;
        @(posedge clk);
        if (!ready) $fatal(1,"blocked reset setup");
        @(negedge clk);
        read_cmd_valid=0;
        repeat (LATENCY+2) @(negedge clk);
        if (!read_rsp_valid) $fatal(1,"stall before reset");
        reset_job();
        repeat (10) @(negedge clk);
        if (read_rsp_valid || busy!=0 || done!=0 || fault) $fatal(1,"ghost response");
        $display("PASS beamforming K=%0d checked %0d results, panel writes %0d plus repeated load at launch",16*WORDS,checks,loads);
        $finish;
    end
    initial begin #400000; $fatal(1,"beamforming watchdog"); end
endmodule
