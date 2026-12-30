// Fixed 16 lanes x 512 bins. Inputs are accepted at one beat per clock,
// including repeated sixteen-way collisions. No job can overlap its drain.
module cp_p4_hist_pipeline #(
    parameter int MAX_BEATS=4096,
    parameter int TAG_W=16
) (
    input logic clk,rst,
    input logic start_valid,
    output logic start_ready,
    input logic [TAG_W-1:0] job_tag,
    output logic busy,
    input logic in_valid,
    output logic in_ready,
    input logic [143:0] in_bins,
    input logic [15:0] in_keep,
    input logic in_last,
    output logic out_valid,
    input logic out_ready,
    output logic [8:0] out_bin,
    output logic [31:0] out_count,
    output logic [TAG_W-1:0] out_job_tag
);
    localparam int CW=$clog2(MAX_BEATS+1);
    localparam int PW=CW+4;
    localparam int SCAN_STAGES=8;
    logic active, collecting, clear, updating, scanning;
    logic [5:0] clear_addr;
    logic [8:0] scan_addr;
    logic [TAG_W-1:0] tag;
    wire launch=start_valid && start_ready;
    wire take=in_valid && in_ready;
    wire space;
    wire issue=scanning && space;
    wire retire=out_valid && out_ready;
    assign busy=!rst && active;
    assign start_ready=!rst && !active;
    assign in_ready=!rst && collecting;
    assign out_job_tag=tag;

    // Exactly 64 edges elapse while every bank is cleared. A 64-cycle input
    // delay hides this sweep without blocking even the first accepted beat.
    // Bubbles shift all-zero write masks and a cleared last bit. Do not reset
    // payload storage. No old mask or last bit can outlive the clear sweep.
    (* shreg_extract="yes" *) logic [160:0] delay [0:63];
    always_ff @(posedge clk) begin
        delay[0] <= {take && in_last,take ? in_keep : 16'b0,in_bins};
        for(int i=1;i<64;i++) delay[i]<=delay[i-1];
    end
    wire [143:0] delayed_bins=delay[63][143:0];
    wire [15:0] delayed_keep=delay[63][159:144];
    wire delayed_last=delay[63][160];
    always_ff @(posedge clk) begin
        if(rst) begin
            active<=0; collecting<=0; clear<=0; updating<=0; scanning<=0;
            clear_addr<=0; scan_addr<=0;
        end else if(launch) begin
            tag<=job_tag;
            active<=1; collecting<=1; clear<=1; updating<=0; scanning<=0;
            clear_addr<=0; scan_addr<=0;
        end else begin
            if(take && in_last) collecting<=0;
            if(clear) begin
                if(&clear_addr) begin clear<=0; updating<=1; end
                else clear_addr<=clear_addr+1'b1;
            end
            if(updating && delayed_last) begin
                updating<=0; scanning<=1;
            end
            if(issue) begin
                if(&scan_addr) scanning<=0;
                else scan_addr<=scan_addr+1'b1;
            end
            if(retire && (&out_bin)) active<=0;
        end
    end

    // A scanned address enters the lane one edge after the last accepted
    // update reaches it. The update writes first. The scan samples one edge
    // later, so even a last-beat hit to bin zero appears in the first word.
    wire [CW-1:0] lane_value [0:15];
    for(genvar lane=0;lane<16;lane++) begin : counters
        cp_p4_hist_lane #(.COUNT_W(CW)) local_hist (
            .clk,.clear,.clear_addr,.update(updating && delayed_keep[lane]),
            .bin_id(delayed_bins[9*lane+:9]),.scanning,.scan_addr,
            .value(lane_value[lane]));
    end

    // Each lane contributes 0..4096 inclusive, hence 13 bits per counter,
    // 14,15,16,17 bits in the four merge levels, and 0..65536 at the root.
    logic [CW:0] pair_sum[0:7];
    logic [CW+1:0] quad_sum[0:3];
    logic [CW+2:0] oct_sum[0:1];
    logic [PW-1:0] total;
    always_ff @(posedge clk) begin
        for(int i=0;i<8;i++) pair_sum[i] <= {1'b0,lane_value[2*i]}+{1'b0,lane_value[2*i+1]};
        for(int i=0;i<4;i++) quad_sum[i] <= {1'b0,pair_sum[2*i]}+{1'b0,pair_sum[2*i+1]};
        for(int i=0;i<2;i++) oct_sum[i] <= {1'b0,quad_sum[2*i]}+{1'b0,quad_sum[2*i+1]};
        total <= {1'b0,oct_sum[0]}+{1'b0,oct_sum[1]};
    end

    // Four stages in the lane, four add levels. Reserve once, retire once.
    // A stalled output can block new scan issues but not in-flight responses.
    logic [SCAN_STAGES-1:0] valids;
    logic [8:0] indexes [0:SCAN_STAGES-1];
    always_ff @(posedge clk) begin
        valids <= rst ? '0 : {valids[SCAN_STAGES-2:0],issue};
        indexes[0] <= scan_addr;
        for(int i=1;i<SCAN_STAGES;i++) indexes[i]<=indexes[i-1];
    end
    wire [PW-1:0] compact_count;
    cp_credit_sink #(.DATA_W(9+PW),.DEPTH(16)) results (
        .clk,.rst,.reserve_valid(scanning),.reserve_ready(space),
        .result_valid(valids[SCAN_STAGES-1]),.result_data({indexes[SCAN_STAGES-1],total}),
        .out_valid,.out_ready,.out_data({out_bin,compact_count}));
    assign out_count={{(32-PW){1'b0}},compact_count};
endmodule
