module compute_top #(
    parameter int unsigned M_COUNT         = 8,
    parameter int unsigned N_COUNT         = 8,
    parameter int unsigned K_COUNT         = 128,
    parameter int unsigned OUT_COUNT       = 64,
    parameter int unsigned LOAD_ADDR_COUNT = 1024,
    parameter int unsigned TAG_WIDTH       = 16,
    parameter int unsigned OUT_VALUE_WIDTH = 48
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         load_valid,
    output logic                         load_ready,
    input  logic [1:0]                   load_kind,
    input  logic [10:0]                  load_addr,
    input  logic [31:0]                  load_data,
    input  logic                         start_valid,
    output logic                         start_ready,
    input  logic [TAG_WIDTH-1:0]         job_tag,
    output logic                         busy,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic [2:0]                   out_row,
    output logic [2:0]                   out_col,
    output logic signed [OUT_VALUE_WIDTH-1:0] out_value,
    output logic [TAG_WIDTH-1:0]         out_job_tag
);
    localparam int ACC_W=25;
    wire load_fire=load_valid && load_ready;
    wire launch=start_valid && start_ready;
    wire retire_last=out_valid && out_ready && (out_row==7) && (out_col==7);
    assign load_ready=!rst && !busy;
    assign start_ready=!rst && !busy && !load_valid;
    always_ff @(posedge clk) begin
        if(rst) busy<=1'b0;
        else if(launch) busy<=1'b1;
        else if(retire_last) busy<=1'b0;
        if(launch) out_job_tag<=job_tag;
    end

    // The loader writes a single lane. Compute reads all banks in parallel.
    logic issuing;
    logic [6:0] k;
    logic rd_valid,rd_first,rd_last,diff_valid,diff_first,diff_last;
    wire [8*9-1:0] row_delta,col_delta;
    wire signed [31:0] bias [0:7];
    always_ff @(posedge clk) begin
        if(rst) begin
            issuing<=0;
            k<=0;
        end else if(launch) begin
            issuing<=1;
            k<=0;
        end else if(issuing) begin
            k<=k+1'b1;
            if(k==127) issuing<=0;
        end
        rd_valid<=!rst && issuing;
        rd_first<=k==0;
        rd_last<=k==127;
        diff_valid<=!rst && rd_valid;
        diff_first<=rd_first;
        diff_last<=rd_last;
    end
    for(genvar lane=0; lane<8;lane++) begin : banks
        (* ram_style="block" *) logic [7:0] a_mem [0:127];
        (* ram_style="block" *) logic [7:0] b_mem [0:127];
        logic [7:0] a_q,b_q,za,zb;
        logic signed [8:0] a_diff,b_diff;
        logic signed [31:0] bias_q;
        always_ff @(posedge clk) begin
            if(load_fire && load_kind==0 && load_addr[9:7]==3'(lane))
                a_mem[load_addr[6:0]]<=load_data[7:0];
            if(load_fire && load_kind==1 && load_addr[2:0]==3'(lane))
                b_mem[load_addr[9:3]]<=load_data[7:0];
            if(load_fire && load_kind==2 && load_addr==11'(lane))
                za<=load_data[7:0];
            if(load_fire && load_kind==2 && load_addr==11'(lane+8))
                zb<=load_data[7:0];
            if(load_fire && load_kind==3 && load_addr==11'(lane))
                bias_q<=$signed(load_data);
            a_q<=a_mem[k];
            b_q<=b_mem[k];
            a_diff<=$signed({1'b0,a_q})-$signed({1'b0,za});
            b_diff<=$signed({1'b0,b_q})-$signed({1'b0,zb});
        end
        assign bias[lane]=bias_q;
        assign row_delta[lane*9+:9]=a_diff;
        assign col_delta[lane*9+:9]=b_diff;
    end

    // 128*255*255 = 8,323,200, so ACC_W with a sign bit is conservative.
    wire [64*ACC_W-1:0] sums;
    wire sums_ready;
    cp_p2_outer_product #(.ROWS(8),.COLS(8),.SAMPLE_W(9),.ACC_W(ACC_W)) macs(
        .clk,.rst,.in_valid(diff_valid),.in_first(diff_first),.in_last(diff_last),
        .row_data(row_delta),.col_data(col_delta),.sums_ready,.sums_flat(sums));

    // Reserve a slot per scalar before its 2x2 leaf samples. A stalled sink
    // pauses this read index while accepted words continue through the tree.
    logic reading;
    logic [5:0] next_coord;
    wire space;
    wire issue=reading && space;
    always_ff @(posedge clk) begin
        if(rst) begin
            reading<=0;
            next_coord<=0;
        end else if(sums_ready) begin
            reading<=1;
            next_coord<=0;
        end else if(issue) begin
            next_coord<=next_coord+1'b1;
            if(next_coord==63) reading<=0;
        end
    end
    wire [ACC_W-1:0] chosen;
    wire chosen_valid;
    cp_indexed_readout #(.ROWS(8),.COLS(8),.WORD_W(ACC_W),.TILE_ROWS(2),.TILE_COLS(2)) readback (
        .clk,.rst,.in_valid(issue),.in_row(next_coord[5:3]),.in_col(next_coord[2:0]),
        .in_words(sums),.out_valid(chosen_valid),.out_word(chosen));

    // One leaf and two merges. Bias is sign-extended to 33 bits before
    // addition, sufficient for any signed 32-bit input plus the complete dot.
    logic [5:0] coord_q [0:3];
    logic signed [31:0] addend_q [0:2];
    logic signed [32:0] result_value;
    logic result_valid;
    always_ff @(posedge clk) begin
        coord_q[0]<=next_coord;
        coord_q[1]<=coord_q[0];
        coord_q[2]<=coord_q[1];
        coord_q[3]<=coord_q[2];
        addend_q[0]<=bias[next_coord[2:0]];
        addend_q[1]<=addend_q[0];
        addend_q[2]<=addend_q[1];
        result_value<=$signed({addend_q[2][31],addend_q[2]})+
                      $signed({{(33-ACC_W){chosen[ACC_W-1]}},chosen});
        result_valid<=!rst && chosen_valid;
    end
    wire [38:0] result;
    cp_credit_sink #(.DATA_W(39),.DEPTH(8)) queue (
        .clk,.rst,.reserve_valid(reading),.reserve_ready(space),
        .result_valid,.result_data({coord_q[3],result_value}),
        .out_valid,.out_ready,.out_data(result));
    assign {out_row,out_col}=result[38:33];
    assign out_value=$signed({{15{result[32]}},result[32:0]});
endmodule
