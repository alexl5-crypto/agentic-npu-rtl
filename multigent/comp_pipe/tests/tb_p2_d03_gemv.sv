// Public-port scoreboard. The reference uses one scalar signed dot product
// per row and knows only the external job latency bound.
module tb_p2_d03_gemv;
    localparam int M=32, K=128, B=K/8, LIMIT=M+B+32;
    bit clk, rst, load_valid, load_matrix, start_valid, out_ready;
    logic load_ready, start_ready, busy, out_valid;
    logic [7:0] load_row, load_block, out_row;
    logic [127:0] load_data;
    logic [15:0] job_tag, out_job_tag;
    logic signed [47:0] out_value;
    compute_top dut (.*);

    logic signed [15:0] weights [0:M-1][0:K-1], x [0:K-1];
    longint signed expected [0:M-1];
    bit active, held;
    logic [71:0] stalled;
    logic [15:0] tag;
    int next_row, cycles, accepted, jobs, rows, stalls, max_ready, aborts;
    int unsigned seed=32'h63c1a971;

    function automatic logic signed [15:0] sample(input int mode, input int index);
        case (mode)
            0: return -16'sd32768;
            1: return 16'sd32767;
            2: return (index%2==0) ? -16'sd32768 : 16'sd32767;
            3: return 16'(index*713+125);
            default: return 16'($urandom);
        endcase
    endfunction

    task automatic step;
        #2;
        if (rst) begin
            if (active) aborts++;
            active=0;
            held=0;
        end else begin
            if (busy!==active) $fatal(1,"busy mismatch at %0d",cycles);
            if (active && (load_ready || start_ready)) $fatal(1,"accepted work while busy");
            if (held && (!out_valid || {out_job_tag,out_row,out_value}!==stalled))
                $fatal(1,"held result changed under backpressure");
            if (load_valid && load_ready) begin
                if (start_valid && start_ready) $fatal(1,"loader priority");
                for (int i=0;i<8;i++) begin
                    if (load_matrix)
                        weights[load_row][int'(load_block)*8+i]=$signed(load_data[i*16+:16]);
                    else
                        x[int'(load_block)*8+i]=$signed(load_data[i*16+:16]);
                end
            end
            if (out_valid) begin
                if (!active || next_row>=M || out_job_tag!==tag || out_row!==8'(next_row))
                    $fatal(1,"unexpected result/tag/row at %0d",cycles);
                if (longint'($signed(out_value))!==expected[next_row])
                    $fatal(1,"row %0d got %0d expected %0d",next_row,out_value,expected[next_row]);
                if (out_ready) begin
                    rows++;
                    next_row++;
                    if (next_row==M) begin
                        active=0;
                        jobs++;
                    end
                end else stalls++;
            end
            held=out_valid && !out_ready;
            stalled={out_job_tag,out_row,out_value};
            if (start_valid && start_ready) begin
                if (active || load_valid) $fatal(1,"illegal job acceptance");
                tag=job_tag;
                next_row=0;
                active=1;
                accepted=cycles;
                for (int r=0;r<M;r++) begin
                    expected[r]=0;
                    for (int i=0;i<K;i++)
                        expected[r]+=longint'($signed(weights[r][i]))*longint'($signed(x[i]));
                end
            end
        end
        clk=1;
        #2;
        if (rst && (busy || out_valid)) $fatal(1,"reset left live result");
        clk=0;
        cycles++;
    endtask

    task automatic write_block(input bit matrix, input int r,b,mode);
        load_valid=1;
        load_matrix=matrix;
        load_row=8'(r);
        load_block=8'(b);
        for (int i=0;i<8;i++)
            load_data[i*16+:16]=sample(mode,r*K+b*8+i);
        #1;
        if (!load_ready) $fatal(1,"idle loader blocked");
        step();
        load_valid=0;
    endtask
    task automatic matrix_load(input int mode);
        // Alternate groups every beat, then change address.
        for (int b=0;b<B;b++)
            for (int r=0;r<M;r++) write_block(1,(r*5)%M,b,mode);
    endtask
    task automatic vector_load(input int mode);
        for (int b=B-1;b>=0;b--) write_block(0,0,b,mode);
    endtask
    task automatic launch(input int id);
        start_valid=1;
        job_tag=16'(id);
        out_ready=1;
        step();
        if (!active || tag!==16'(id)) $fatal(1,"start missing");
        start_valid=0;
        job_tag=~job_tag;
    endtask
    task automatic finish_job(input bit stall);
        int elapsed;
        while (active) begin
            elapsed=cycles-accepted;
            if (elapsed>1200 || (!stall && elapsed>LIMIT)) $fatal(1,"latency exceeded");
            out_ready=!stall || (elapsed>100 && ($urandom_range(0,3)!=0));
            step();
        end
        elapsed=cycles-accepted-1;
        if (!stall && elapsed>max_ready) max_ready=elapsed;
        out_ready=1;
        repeat (3) step();
    endtask
    task automatic reset_job;
        rst=1;
        repeat (2) step();
        rst=0;
        step();
    endtask

    initial begin
        seed=$urandom(seed);
        reset_job();
        matrix_load(0);
        vector_load(0);
        // Keep start and its tag stable across the priority write.
        start_valid=1;
        job_tag=16'h9712;
        write_block(1,0,0,0);
        if (active) $fatal(1,"priority collision");
        launch(16'h9712);
        finish_job(0);
        vector_load(1);
        launch(1);
        finish_job(1);
        matrix_load(2);
        vector_load(3);
        launch(2);
        finish_job(0);
        matrix_load(4);
        for (int j=0;j<16;j++) begin
            if (j%4!=3) vector_load(4);
            if (j%4==2) write_block(1,M-1-j,B-1,4);
            launch(8192+j);
            finish_job(j%3==1);
        end
        launch(201);
        repeat (4) step();
        reset_job();
        matrix_load(4);
        vector_load(4);
        launch(202);
        out_ready=0;
        repeat (B+35) step();
        if (!held) $fatal(1,"missing stalled result before abort");
        reset_job();
        matrix_load(3);
        vector_load(4);
        launch(65535);
        finish_job(0);
        repeat (10) step();
        if (jobs!=20 || rows!=20*M || aborts!=2 || stalls<80)
            $fatal(1,"incomplete coverage");
        $display("PASS GEMV M=%0d K=%0d jobs=%0d rows=%0d aborts=%0d stalled_cycles=%0d ready_max=%0d bound=%0d", M,K,jobs,rows,aborts,stalls,max_ready,LIMIT);
        $finish;
    end
endmodule
