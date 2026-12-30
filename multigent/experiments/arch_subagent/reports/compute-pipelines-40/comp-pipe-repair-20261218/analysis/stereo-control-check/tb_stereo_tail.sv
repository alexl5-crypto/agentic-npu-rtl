module tb_stereo_tail;
  bit clk=0;
  always #5 clk=~clk;
  logic rst=1, lv=0, le=0, op=0, grp=0, sv=0, qv=0, qe=0, ready=1;
  logic [5:0] k=0;
  logic [11:0] idx=0;
  logic [511:0] data='0;
  wire lr,sr,qr,rv,err;
  wire [63:0] reply;
  wire [1:0] busy,done;
  int tails=0,good=0,bad=0;
  b0001_04_stereo_top dut (.clk,.rst,
    .in_load_valid(lv),.out_load_ready(lr),.in_load_data(data),.in_load_engine(le),
    .in_load_operand(op),.in_load_group(grp),.in_load_k_addr(k),
    .in_start_valid(sv),.out_start_ready(sr),.in_start_mask(2'b11),.in_start_sum_clear_mask(2'b11),
    .in_resreq_valid(qv),.out_resreq_ready(qr),.in_resreq_engine(qe),.in_resreq_index(idx),
    .out_resp_valid(rv),.in_resp_ready(ready),.out_resp_data(reply),
    .out_busy(busy),.out_done(done),.out_error_sticky(err));
  task automatic run(input int job, tail);
    for(int j=0;j<64;j++)
      for(int g=0;g<2;g++)
        for(int o=0;o<2;o++)
          for(int e=0;e<2;e++) begin
            lv=1;le=e[0];grp=g[0];op=o[0];k=j[5:0];data='0;
            if(g==0 && j==62)begin
              if(o==0)data[31:16]=16'd2;else data[15:0]=16'd3;
            end
            if(g==0 && j==63) data[15:0]=o==0?16'(tail):16'd7;
            #1;if(!lr)$fatal(1,"load refused");
            @(negedge clk);
          end
    lv=0;sv=1;#1;if(!sr)$fatal(1,"start refused");
    @(negedge clk);sv=0;
    while(done!=3)@(negedge clk);
    for(int e=0;e<2;e++)
      for(int r=0;r<2;r++)begin
        int want;
        want=r==0?tail*7:6;
        qv=1;qe=e[0];idx=12'(56*r);#1;
        if(!qr)$fatal(1,"read refused");
        @(negedge clk);qv=0;
        while(!rv)@(negedge clk);
        if(err)$fatal(1,"error asserted");
        $display("job=%0d camera=%0d row=%0d col=0 expected=%0d observed=%0d %s",
                job,e,r,want,reply,reply===64'(want)?"  PASS":"  FAIL");
        if(reply!==64'(want)) begin
          if(r==1)$fatal(1,"k62 control failed");
          bad++;
        end else good++;
        @(negedge clk);
      end
  endtask
  initial begin
    repeat(3)@(negedge clk);rst=0;
    run(1,5);run(2,11);run(3,0);
    $display("RESULT matches=%0d mismatches=%0d",good,bad);
    if(bad)$fatal(1,"final-K outputs incorrect");
    $finish;
  end
  initial begin #100000; $fatal(1,"timeout"); end
endmodule
