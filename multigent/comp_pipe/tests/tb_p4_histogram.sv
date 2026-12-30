`timescale 1ns/1ps
// Independent scoreboard operates only on accepted public transactions.
module tb_p4_histogram;
    bit clk=0;
    always #5 clk=~clk;
    logic rst=1, start_valid=0, start_ready, busy;
    logic [15:0] job_tag=0;
    logic in_valid=0, in_ready, in_last=0;
    logic [143:0] in_bins='0;
    logic [15:0] in_keep='0;
    logic out_valid, out_ready=0;
    logic [8:0] out_bin;
    logic [31:0] out_count;
    logic [15:0] out_job_tag;
    compute_top dut(.*);

    integer expected_counts[0:511];
    integer cycle=0, replies=0, jobs=0, aborts=0, stalls=0, beats=0;
    integer idx=0, received=0, last_cycle=0, max_tail=0, max_count=0;
    bit active=0, sealed=0, stalled=0, full_rate=0;
    logic [15:0] expected_tag;
    logic [56:0] held;
    always @(posedge clk) begin
        cycle++;
        if(rst) begin
            if(out_valid) $fatal(1,"valid asserted during reset");
            if(active) aborts++;
            active=0; sealed=0; stalled=0;
        end else begin
            if(busy!==active || (active && start_ready)) $fatal(1,"busy contract at %0d",cycle);
            if(stalled && (!out_valid || {out_job_tag,out_bin,out_count}!==held))
                $fatal(1,"unretired bin changed");
            stalled=out_valid && !out_ready;
            if(stalled) stalls++;
            held={out_job_tag,out_bin,out_count};
            if(out_valid) begin
                if(!active || !sealed || idx>=512) $fatal(1,"stale or premature result");
                if(out_job_tag!==expected_tag || out_bin!==9'(idx) || out_count!==expected_counts[idx])
                    $fatal(1,"tag %0d index %0d expected %0d received tag %0d bin %0d count %0d",
                        expected_tag,idx,expected_counts[idx],out_job_tag,out_bin,out_count);
                if(out_ready) begin
                    replies++;
                    if(expected_counts[idx]>max_count) max_count=expected_counts[idx];
                    if(idx==511) begin
                        if(full_rate && cycle-last_cycle>2048) $fatal(1,"dump exceeded 2048 cycles");
                        if(full_rate && cycle-last_cycle>max_tail) max_tail=cycle-last_cycle;
                        active=0; jobs++;
                    end
                    idx++;
                end
            end
            if(start_valid && start_ready) begin
                if(active) $fatal(1,"job overlap");
                active=1; sealed=0; idx=0; received=0; expected_tag=job_tag;
                for(int b=0;b<512;b++) expected_counts[b]=0;
            end
            if(in_valid) begin
                if(!active || sealed || !in_ready) $fatal(1,"failed input II=1");
                for(int l=0;l<16;l++) if(in_keep[l]) expected_counts[in_bins[9*l+:9]]++;
                beats++; received++;
                if(in_last) begin
                    if(received>4096) $fatal(1,"driver error");
                    sealed=1; last_cycle=cycle;
                end
            end
        end
    end

    task automatic reset_once;
        rst=1; in_valid=0; in_last=0; start_valid=0;
        @(negedge clk); rst=0;
    endtask
    task automatic run_job(input int job,nbeats,pattern,abort_case,input bit pause_sink);
        int delay_clocks;
        full_rate=!pause_sink; out_ready=!pause_sink;
        job_tag=16'(job*4099+97); start_valid=1;
        do @(negedge clk); while(!active);
        start_valid=0; job_tag=~job_tag;
        for(int n=0;n<nbeats;n++) begin
            if(pattern==4 && n%7==1) begin
                in_valid=0; in_bins='1; in_keep='1; in_last=1;
                repeat(2) @(negedge clk);
            end
            in_valid=1; in_last=n==nbeats-1;
            in_keep='1;
            for(int l=0;l<16;l++) begin
                case(pattern)
                    0: begin in_bins[9*l+:9]=9'(l); in_keep='0; end
                    1: in_bins[9*l+:9]=9'd511;
                    2: in_bins[9*l+:9]=9'((n*16+l)%512);
                    3: in_bins[9*l+:9]=9'((l<8 ? 0 : 64*(l-8)) + (n & 1));
                    4: begin
                        in_bins[9*l+:9]=9'($urandom);
                        in_keep[l]=1'($urandom);
                        if(in_last) in_keep='0;
                    end
                    default: begin
                        in_bins[9*l+:9]=9'(n==nbeats-1 ? 0 : (l%4)*127);
                        if(n==nbeats-1) in_keep=16'h8011;
                    end
                endcase
            end
            @(negedge clk);
            if((abort_case==1 && n==3) || (abort_case==2 && n==167)) begin
                reset_once(); return;
            end
        end
        in_valid=0; in_last=0; in_keep='1; in_bins='1;
        if(abort_case==3) begin
            repeat(10) @(negedge clk);
            reset_once(); return;
        end
        if(pause_sink) begin
            while(!out_valid) @(negedge clk);
            repeat(37) @(negedge clk);
        end
        delay_clocks=0;
        while(active) begin
            if(pause_sink) begin
                if(abort_case==4 && idx==511 && out_valid) begin
                    out_ready=0; repeat(20) @(negedge clk);
                    reset_once(); return;
                end
                if(idx==511 && delay_clocks<23) begin
                    out_ready=0; delay_clocks++;
                end else out_ready=(cycle%17>=4 && cycle%5!=3);
            end
            @(negedge clk);
        end
    endtask
    initial begin
        repeat(3) @(negedge clk); rst=0;
        run_job(0,1,0,0,0);
        run_job(1,1,1,0,1);
        run_job(2,4096,1,0,0);
        run_job(3,32,2,0,0);
        run_job(4,65,3,0,1);
        run_job(5,512,4,0,1);
        run_job(6,301,5,0,0);
        run_job(7,64,1,1,0);
        run_job(8,1,0,0,0);
        run_job(9,512,1,2,0);
        run_job(10,63,2,0,1);
        run_job(11,72,3,3,1);
        run_job(12,64,5,0,1);
        run_job(13,257,4,4,1);
        run_job(14,1,0,0,1);
        run_job(15,4096,2,0,0);
        run_job(16,4096,4,0,1);
        repeat(12) @(negedge clk);
        if(jobs!=13 || aborts!=4 || max_count!=65536 || stalls<100)
            $fatal(1,"coverage jobs %0d aborts %0d max_count %0d stalls %0d",jobs,aborts,max_count,stalls);
        $display("PASS histogram jobs=%0d aborted=%0d beats=%0d replies=%0d peak_count=%0d stalled_clocks=%0d max_ready_tail=%0d",
            jobs,aborts,beats,replies,max_count,stalls,max_tail);
        $finish;
    end
    initial begin #1200000; $fatal(1,"timeout"); end
endmodule
