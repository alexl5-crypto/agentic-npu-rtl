// One add/compare/select transition per edge, with the feedback cut only at
// state boundaries. Compare raw sums concurrently with both saturations.
module cp_p3_acs_cell #(
    parameter int MW=24,CW=8
)(
    input logic [MW-1:0] a,b,
    input logic [CW-1:0] ca,cb,
    output logic [MW-1:0] result,
    output logic choose_b
);
    wire [MW:0] xa={1'b0,a} + (MW+1)'(ca);
    wire [MW:0] xb={1'b0,b} + (MW+1)'(cb);
    wire raw_b = xb < xa;
    wire [MW-1:0] sa = xa[MW] ? '1 : xa[MW-1:0];
    wire [MW-1:0] sb = xb[MW] ? '1 : xb[MW-1:0];
    assign result=raw_b ? sb : sa;
    // If both sums saturate, or B equals MAX while A overflows, A wins the tie.
    assign choose_b=raw_b && !xb[MW] && !(&xb[MW-1:0]);
endmodule
module cp_p3_trellis #(
    parameter int N=64,MW=24,CW=8,TW=16,SW=6
)(
    input logic clk,rst,start_valid,output logic start_ready,
    input logic [N*MW-1:0] start_metrics,
    input logic [TW-1:0] job_tag,output logic busy,
    input logic in_valid,output logic in_ready,input logic [2*N*CW-1:0] in_costs,
    output logic out_valid,input logic out_ready,
    output logic [N*MW-1:0] out_metrics,output logic [N-1:0] out_decisions,
    output logic [SW-1:0] out_step,output logic [TW-1:0] out_job_tag
);
    logic active, cost_valid, commit_valid;
    logic [SW:0] accepted;
    logic [SW-1:0] index_q,index_done;
    logic [TW-1:0] tag;
    logic [N*MW-1:0] state_q;
    logic [N-1:0] decision_q;
    logic [2*N*CW-1:0] costs;
    wire space;
    assign busy=!rst && active;
    assign start_ready=!rst && !active;
    wire launch=start_valid && start_ready;
    wire eligible=active && !accepted[SW];
    assign in_ready=eligible && space;
    wire take=in_ready && in_valid;
    always_ff @(posedge clk)begin
        if(rst)begin
            active<=0;
            accepted<=0;
        end else if(launch)begin
            accepted<=0;active<=1;
        end else begin
            if(take)accepted<=accepted+1'b1;
            if(out_valid && out_ready && (&out_step))active<=0;
        end
        if(launch)tag<=job_tag;
        costs<=in_costs;
        cost_valid<=!rst && take;
        commit_valid<=!rst && cost_valid;
        index_q<=accepted[SW-1:0];index_done<=index_q;
    end
    for(genvar i=0;i<N;i++)begin : state
        localparam int P=i/2, Q=P+N/2;
        wire [MW-1:0] next_value;
        wire decision;
        cp_p3_acs_cell #(.MW(MW),.CW(CW)) acs(
            .a(state_q[MW*P+:MW]),.b(state_q[MW*Q+:MW]),
            .ca(costs[2*i*CW+:CW]),.cb(costs[(2*i+1)*CW+:CW]),
            .result(next_value),.choose_b(decision));
        always_ff @(posedge clk)begin
            if(launch)state_q[MW*i+:MW]<=start_metrics[MW*i+:MW];
            else if(cost_valid)state_q[MW*i+:MW]<=next_value;
            decision_q[i]<=decision;
        end
    end
    cp_striped_credit_sink #(.DATA_W(N*MW+N+SW+TW),.DEPTH(8)) replies(
        .clk,.rst,.reserve_valid(eligible&&in_valid),.reserve_ready(space),
        .result_valid(commit_valid),.result_data({tag,index_done,decision_q,state_q}),
        .out_valid,.out_ready,.out_data({out_job_tag,out_step,out_decisions,out_metrics}));
endmodule
