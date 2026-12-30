// Independent scalar arithmetic and public-transaction oracle for the
// fixed 4 x 64 x 512, sixteen-lane recurrent projection contract.
module tb_p2_b1_lstm;
    bit clk, rst, start_valid, load_valid, load_operand_sel, req_valid, rsp_ready;
    bit [3:0] start_mask, sum_clear_mask;
    bit [1:0] load_engine_id, req_engine_id;
    bit [5:0] load_group_index, req_row_index;
    bit [4:0] load_addr_word;
    bit [511:0] load_data;
    logic start_ready, load_ready, req_ready, rsp_valid, error_pulse;
    logic [3:0] engine_busy, engine_done;
    logic [1:0] rsp_engine_id, rsp_status;
    logic [5:0] rsp_row_index;
    logic signed [63:0] rsp_data;

    b0001_07_lstm_top dut (.*);
    bit signed [15:0] weights [0:3][0:63][0:511], vec [0:511];
    longint signed expected [0:3][0:63];
    int checked, failed_reads, stalled, loads, starts, ticks, max_latency;
    int started_at [0:3];
    int unsigned seed=32'h917fc121;

    task automatic step(input bit error_expected=0);
        #2;
        clk=1;
        #2;
        ticks++;
        if (error_pulse!==error_expected) $fatal(1,"wrong error indication t=%0d",ticks);
        if (rst && (|engine_done || |engine_busy || rsp_valid))
            $fatal(1,"reset kept control or a result");
        for (int e=0;e<4;e++) begin
            if (engine_busy[e] && engine_done[e]) $fatal(1,"busy and done");
            if (engine_busy[e] && ticks-started_at[e]>=40) $fatal(1,"compute bound engine %0d",e);
            if (engine_done[e] && started_at[e]>=0) begin
                if (ticks-started_at[e]>max_latency) max_latency=ticks-started_at[e];
                started_at[e]=-1;
            end
        end
        clk=0;
    endtask

    task automatic reset_now;
        rst=1;
        repeat(2) step();
        for (int e=0;e<4;e++) started_at[e]=-1;
        rst=0;
        step();
    endtask

    task automatic drive_load(input bit weight, input int e,r,b,phase);
        bit signed [15:0] value;
        load_valid=1;
        load_operand_sel=weight;
        load_engine_id=2'(e);
        load_group_index=6'(r);
        load_addr_word=5'(b);
        load_data={16{32'he5d056a3}};
        for (int i=0;i<16;i++) begin
            if (phase==0 && (!weight || r==0)) value=-16'sd32768;
            else if (phase==0 && r==1) value=16'sd32767;
            else if (phase==2) value=16'(r*131+e*241+b*16+i-730);
            else value=16'($urandom);
            load_data[i*16+:16]=value;
            if (weight) weights[e][r][16*b+i]=value;
            else vec[16*b+i]=value;
        end
        #1;
        if (!load_ready) $fatal(1,"idle target load refused");
        loads++;
    endtask

    task automatic load_all(input int phase);
        for (int b=0;b<32;b++) begin
            for (int r=0;r<64;r++)
                for (int e=0;e<4;e++) begin
                    drive_load(1,e,(r*9)%64,b,phase);
                    step();
                end
            // The vector has one logical copy. Its engine ID is immaterial.
            drive_load(0,b%4,0,b,phase);
            step();
        end
        load_valid=0;
    endtask

    task automatic drive_start(input bit [3:0] mask);
        start_mask=mask;
        sum_clear_mask=mask;
        start_valid=1;
        #1;
        if (!start_ready) $fatal(1,"start refused");
        for (int e=0;e<4;e++) begin
            if (mask[e]) begin
                started_at[e]=ticks+1;
                starts++;
                for (int r=0;r<64;r++) begin
                    expected[e][r]=0;
                    for (int k=0;k<512;k++)
                        expected[e][r]+=longint'(weights[e][r][k])*longint'(vec[k]);
                end
            end
        end
    endtask

    task automatic launch(input bit [3:0] mask);
        drive_start(mask);
        step();
        start_valid=0;
        if ((engine_busy&mask)!==mask || |(engine_done&mask)) $fatal(1,"bad launch");
    endtask

    task automatic drain;
        repeat (41) begin
            if (&engine_done && engine_busy==0) return;
            step();
        end
        $fatal(1,"engines did not complete");
    endtask

    task automatic read_row(input int e,r,hold, input bit [3:0] restart=0);
        longint signed value;
        bit [1:0] status;
        status=engine_done[e] ? 2'b00 : 2'b01;
        value=engine_done[e] ? expected[e][r] : 0;
        if (status==0) checked++; else failed_reads++;
        req_engine_id=2'(e);
        req_row_index=6'(r);
        req_valid=1;
        rsp_ready=0;
        if (restart!=0) drive_start(restart);
        #1;
        if (!req_ready || rsp_valid) $fatal(1,"request refused");
        step();
        req_valid=0;
        start_valid=0;
        req_engine_id=~req_engine_id;
        req_row_index=~req_row_index;
        for (int i=0;i<=hold;i++) begin
            if (!rsp_valid || req_ready || rsp_engine_id!==2'(e) || rsp_row_index!==6'(r) ||
                rsp_status!==status || rsp_data!==value)
                $fatal(1,"snapshot mismatch t=%0d e=%0d r=%0d value=%0d expected=%0d status=%0d expected=%0d",
                       ticks,e,r,rsp_data,value,rsp_status,status);
            if (i<hold) begin
                stalled++;
                step();
            end
        end
        rsp_ready=1;
        step();
        rsp_ready=0;
        if (rsp_valid || !req_ready) $fatal(1,"reply did not retire exactly once");
    endtask

    task automatic read_all;
        for (int r=0;r<64;r++)
            for (int e=0;e<4;e++)
                read_row(e,(r*13)%64,(e+r)%3);
    endtask

    initial begin
        seed=$urandom(seed);
        reset_now();
        read_row(2,9,2);
        load_all(0);
        start_valid=1;
        start_mask=4'hf;
        sum_clear_mask=4'hd;
        step(1);
        start_valid=0;
        if (engine_busy!=0 || engine_done!=0) $fatal(1,"start missing clear was accepted");

        launch(4'hf);
        read_row(0,0,3);
        // A busy-target write, shared vector write and masked restart must fail.
        load_valid=1;
        load_engine_id=2;
        load_group_index=0;
        load_operand_sel=1;
        load_data='0;
        load_addr_word=0;
        step(1);
        load_operand_sel=0;
        step(1);
        load_valid=0;
        start_valid=1;
        start_mask=4'h2;
        sum_clear_mask=4'h2;
        step(1);
        start_valid=0;
        drain();
        read_all();

        for (int b=0;b<32;b++) begin
            drive_load(0,3,0,b,1);
            step();
        end
        load_valid=0;
        // Preserve the historical response even after the next job finishes.
        read_row(0,0,48,4'b0101);
        if (engine_done!==4'hf) $fatal(1,"partial restart lost idle done bits");
        launch(4'b0010);
        // Loading an idle row while another engine runs is legal. The final
        // load can also coincide with a start on that target.
        drive_load(1,3,63,0,1);
        step();
        drive_load(1,3,63,31,1);
        launch(4'b1000);
        load_valid=0;
        read_row(3,63,1);
        drain();
        read_all();

        launch(4'hf);
        repeat (9) step();
        req_valid=1;
        step();
        req_valid=0;
        if (!rsp_valid) $fatal(1,"missing in-flight error response");
        reset_now();
        read_row(0,0,0);
        load_all(1);
        launch(4'hf);
        drain();
        read_all();
        if (checked!=769 || failed_reads!=4) $fatal(1,"incomplete read coverage");
        $display("PASS LSTM concurrent=4 rows=64 lanes=16 K=512 checked=%0d not_done=%0d load_beats=%0d starts=%0d stall_cycles=%0d max_compute=%0d bound=40",checked,failed_reads,loads,starts,stalled,max_latency);
        $finish;
    end
endmodule
