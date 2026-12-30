module tb_p2_affine8x8;
    bit clk=0, rst=1;
    always #5 clk=~clk;
    logic load_valid,load_ready,start_valid,start_ready,busy,out_valid,out_ready;
    logic [1:0] load_kind;
    logic [10:0] load_addr;
    logic [31:0] load_data;
    logic [15:0] job_tag,out_job_tag;
    logic [2:0] out_row,out_col;
    logic signed [47:0] out_value;
    compute_top dut(.*);

    longint a[0:7][0:127], b[0:127][0:7], za[0:7],zb[0:7],bias[0:7];
    longint expected[0:63];
    logic [15:0] tag;
    logic [69:0] prev;
    bit held=0,active=0,strict=0;
    int tick=0, launches=0, replies=0, ndx=0, elapsed=0, complete=0, stalls=0;
    int max_ready_cycles=0;
    task automatic step;
        logic [69:0] here;
        #1;
        tick++;
        if(tick>50000) $fatal(1,"timeout");
        here={out_job_tag,out_row,out_col,out_value};
        if(rst) begin
            if(out_valid || (load_valid && load_ready) || (start_valid && start_ready))
                $fatal(1,"transfer in reset");
            active=0;held=0;ndx=0;
        end else begin
            if(busy!==active) $fatal(1,"busy mismatch at %0d",tick);
            if(held && (!out_valid || here!==prev)) $fatal(1,"stalled data changed");
            if(active) begin
                if(start_ready||load_ready) $fatal(1,"ready during job");
                elapsed++;
                if(strict && elapsed>512) $fatal(1,"job latency");
            end
            if(load_valid && !active && (!load_ready || start_ready)) $fatal(1,"load priority lost");
            if(load_valid && load_ready) begin
                case(load_kind)
                    0: a[load_addr[9:7]][load_addr[6:0]]=64'(load_data[7:0]);
                    1: b[load_addr[9:3]][load_addr[2:0]]=64'(load_data[7:0]);
                    2: if(load_addr<8) za[load_addr[2:0]]=64'(load_data[7:0]);
                       else zb[load_addr[2:0]]=64'(load_data[7:0]);
                    3: bias[load_addr[2:0]]=64'($signed(load_data));
                endcase
            end
            if(start_valid && start_ready) begin
                if(active||load_valid) $fatal(1,"illegal start");
                active=1;ndx=0;elapsed=0;tag=job_tag;launches++;
                for(int r=0;r<8;r++) begin
                    for(int c=0;c<8;c++) begin
                        expected[r*8+c]=bias[c];
                        for(int k=0;k<128;k++)
                            expected[r*8+c]+=(a[r][k]-za[r])*(b[k][c]-zb[c]);
                    end
                end
            end
            if(out_valid) begin
                if(!active || ndx>=64 || out_job_tag!==tag || {out_row,out_col}!==6'(ndx) ||
                   out_value!==expected[ndx][47:0])
                    $fatal(1,"job %0d word %0d expected %0d got %0d (%0d,%0d) tag=%h",
                        launches,ndx,expected[ndx],out_value,out_row,out_col,out_job_tag);
                if(out_ready) begin
                    replies++;ndx++;
                    if(ndx==64) begin
                        complete++;
                        active=0;
                        if(strict && elapsed>max_ready_cycles) max_ready_cycles=elapsed;
                    end
                end
            end
            held=out_valid&&!out_ready;
            if(held) stalls++;
            prev=here;
        end
        @(negedge clk);
    endtask
    task automatic put(input int kind,addr,input logic [31:0] data);
        load_valid=1;
        load_kind=2'(kind);load_addr=11'(addr);load_data=data;
        step();
        load_valid=0;
    endtask
    task automatic fill(input int mode);
        for(int i=0;i<1024;i++) begin
            case(mode)
                0: begin
                    put(0,i,(i/128)%2==0?255:0);
                    put(1,i,i%2==0?255:0);
                end
                1: begin
                    put(0,i,((i*131)+(i/128)*37));
                    put(1,i,((i*39)+(i/8)*7));
                end
                default: begin
                    put(0,i,$urandom);
                    put(1,i,$urandom);
                end
            endcase
        end
        for(int i=0;i<8;i++) begin
            put(2,i,mode==0?((i%2==0)?0:255):$urandom);
            put(2,i+8,mode==0?((i%2==0)?0:255):$urandom);
            put(3,i,mode==0?((i%2==0)?32'h7fffffff:32'h80000000):$urandom);
        end
    endtask
    task automatic launch(input int serial,input bit simultaneous);
        job_tag=16'(serial*199);start_valid=1;
        if(simultaneous) put(3,6,32'h80000000);
        step();
        if(!active) $fatal(1,"launch refused");
        start_valid=0;
    endtask
    task automatic finish_job(input bit force_ready);
        strict=force_ready;
        while(active) begin
            out_ready=force_ready || (elapsed>185 && $urandom_range(0,3)!=0 &&
                (ndx!=63 || elapsed>300));
            step();
        end
        strict=0;
        repeat(2) step();
    endtask
    initial begin
        load_valid=0;start_valid=0;out_ready=1;
        repeat(3) step();rst=0;
        fill(0);launch(1,0);finish_job(1);
        launch(2,1);finish_job(0);
        fill(1);launch(3,0);finish_job(1);
        for(int j=4;j<=8;j++) begin
            fill(2);launch(j,0);finish_job(j%2==0);
        end
        // Abort a partially computed job and a fully stalled drain.
        launch(9,0);repeat(46) step();rst=1;step();rst=0;
        fill(2);out_ready=0;launch(10,0);repeat(210) step();
        if(!held) $fatal(1,"expected stalled output");
        rst=1;step();rst=0;
        fill(2);launch(11,1);finish_job(1);
        if(complete!=9 || replies!=576 || stalls<150) $fatal(1,"coverage");
        $display("PASS affine completed=%0d replies=%0d aborts=2 stalls=%0d longest_ready_job=%0d",complete,replies,stalls,max_ready_cycles);
        $finish;
    end
endmodule
