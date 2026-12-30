`timescale 1ns/1ps
module tb_p3_fir;
    logic clk=0, rst=1, in_valid=0,in_ready,out_valid,out_ready=0;
    logic [127:0] in_samples;
    logic [511:0] in_coeffs;
    logic [15:0] in_tag,out_tag;
    logic [383:0] out_samples;
    compute_top dut(.*);
    always #5 clk=~clk;
    typedef struct packed {logic [399:0] word; int arrived;} item_t;
    item_t q[$];
    logic signed [15:0] hist[8][32];
    bit fire,stalled,steady;
    logic [399:0] hold;
    int cycle=0,checked=0,dropped=0,accepted=0,prev=0;
    always @(posedge clk) begin
        item_t v;
        longint signed acc,x,h;
        cycle++;
        fire=!rst && in_ready && in_valid;
        if(rst) begin
            if(out_valid) $fatal(1,"valid during reset");
            dropped+=q.size(); q.delete(); stalled=0;prev=0;
            for(int i=0;i<8;i++)for(int j=0;j<32;j++)hist[i][j]=0;
        end else begin
            if(stalled && (!out_valid || {out_tag,out_samples}!==hold))$fatal(1,"stall");
            stalled=out_valid && !out_ready;hold={out_tag,out_samples};
            if(out_valid && out_ready) begin
                if(!q.size()) $fatal(1,"duplicate");
                v=q.pop_front();
                if(v.word!==hold)$fatal(1,"FIR mismatch %h vs %h",v.word,hold);
                if(steady && (cycle-v.arrived>32 || (prev!=0 && prev!=cycle-1)))$fatal(1,"rate or latency");
                checked++;prev=cycle;
            end
            if(fire)begin
                v.arrived=cycle;v.word[399:384]=in_tag;
                for(int i=0;i<8;i++)begin
                    for(int j=31;j>0;j--)hist[i][j]=hist[i][j-1];
                    hist[i][0]=$signed(in_samples[16*i+:16]);
                    acc=0;
                    for(int j=0;j<32;j++)begin
                        x=64'($signed(hist[i][j]));h=64'($signed(in_coeffs[16*j+:16]));
                        acc+=x*h;
                    end
                    v.word[48*i+:48]=acc[47:0];
                end
                q.push_back(v);accepted++;
            end
        end
    end
    task automatic drive(input int n);
        in_tag=16'(n*13);
        for(int i=0;i<8;i++)in_samples[16*i+:16]=(n<35)?16'h8000:16'($urandom);
        for(int j=0;j<32;j++)in_coeffs[16*j+:16]=(n<35)?16'h8000:((n<67)?(j==n-35?16'h7fff:16'h0):16'($urandom));
    endtask
    initial begin
        repeat(3)@(negedge clk);
        rst=0; steady=1;out_ready=1;
        for(int i=0;i<220;i++)begin drive(i);in_valid=1;@(negedge clk);if(!fire)$fatal(1,"II");end
        in_valid=0;repeat(35)@(negedge clk);if(q.size()!=0)$fatal(1,"startup");steady=0;
        for(int i=0;i<1150;i++)begin
            if(!in_valid||fire) begin drive(240+i);in_valid=i%7!=1;end
            out_ready=(i%101>29)&&(i%6!=1);@(negedge clk);
        end
        out_ready=0;
        repeat(45) begin if(!in_valid||fire)begin drive(cycle);in_valid=1;end @(negedge clk);end
        if(!out_valid||q.size()<2)$fatal(1,"reset coverage");
        rst=1;in_valid=0;repeat(2)@(negedge clk);rst=0;out_ready=1;steady=1;
        for(int n=0;n<100;n++)begin drive(1700+n);in_valid=1;@(negedge clk);if(!fire)$fatal(1,"post reset");end
        in_valid=0;repeat(35)@(negedge clk);
        if(q.size()!=0 || checked+dropped!=accepted)$fatal(1,"lost data");
        $display("PASS FIR checked=%0d channels=%0d aborted=%0d",checked,checked*8,dropped);$finish;
    end
    initial begin #35000;$fatal(1,"timeout");end
endmodule
