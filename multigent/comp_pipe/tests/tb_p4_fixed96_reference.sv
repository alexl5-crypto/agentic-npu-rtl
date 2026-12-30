module tb_p4_fixed96_reference;
    localparam int N=96,H=4;
    bit clk=0; always #5 clk=~clk;
    logic rst=1,in_valid=0,out_valid;
    logic [N*16-1:0] q_flat;
    logic [H*N*16-1:0] keys_flat;
    logic [H*48-1:0] out_sums;
    logic [15:0] in_tag,out_tag;
    compute_top dut(.*);
    typedef struct packed {int due; logic [15:0] tag; logic [H*48-1:0] sums;} beat_t;
    beat_t q[$];
    int cycle,checked,flushed;
    always @(posedge clk) begin
        beat_t v;
        longint a,b,total;
        cycle++;
        if(rst) begin
            flushed+=q.size(); q.delete();
            
        end else begin
            if(out_valid!==(q.size()!=0 && q[0].due==cycle)) $fatal(1,"latency/valid %d",cycle);
            if(out_valid) begin
                v=q.pop_front();
                if({out_tag,out_sums}!=={v.tag,v.sums})$fatal(1,"wrong product bundle/tag %h",v.tag);
                checked++;
            end
            if(in_valid) begin
                v.due=cycle+10;v.tag=in_tag;
                for(int j=0;j<H;j++) begin
                    total=0;
                    for(int i=0;i<N;i++) begin
                        a=64'($signed(q_flat[16*i+:16]));
                        b=64'($signed(keys_flat[16*(j*N+i)+:16]));
                        total+=a*b;
                    end
                    v.sums[48*j+:48]=total[47:0];
                end
                q.push_back(v);
            end
        end
    end
    always @(posedge clk) if(rst) begin #1; if(out_valid)$fatal(1,"reset valid"); end
    initial begin
        repeat(4) @(negedge clk);
        for(int id=0;id<1100;id++)begin
            rst=id==506 || id==839;
            in_valid=id<450 || id%7!=0;
            in_tag=16'(id*5533);
            for(int i=0;i<N;i++)begin
                q_flat[i*16+:16]=id<4?(id[0]?16'h8000:16'h7fff):
                    id<N+4?(id==4+i?16'h8000:16'h0000):16'($urandom);
                for(int j=0;j<H;j++)keys_flat[16*(j*N+i)+:16]=id<4?(id[1]?16'h8000:16'h7fff):
                    id<N+4?16'(j+1):16'($urandom);
            end
            @(negedge clk);
        end
        in_valid=0;repeat(20)@(negedge clk);
        if(q.size() || checked<900 || flushed==0)$fatal(1,"missing score");
        $display("PASS %0d x %0d checked %0d bundles, %0d scores, flushed %0d, latency=10",H,N,checked,H*checked,flushed);
        $finish;
    end
    initial begin #20000;$fatal(1,"timeout");end
endmodule
