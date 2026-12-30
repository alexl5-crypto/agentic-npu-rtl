module group_engine #(
    parameter int LANES_PER_GROUP = 16,
    parameter int ELEM_W          = 16,
    parameter int TAG_W           = 12,
    parameter int SUM_W           = 48,
    parameter int OUT_FIFO_DEPTH  = 16,
    parameter int CORE_LATENCY    = 6
) (
    input  logic                               clk,
    input  logic                               rst,
    input  logic                               in_valid_g,
    output logic                               in_ready_g,
    input  logic [LANES_PER_GROUP*ELEM_W-1:0] a_g_flat,
    input  logic [LANES_PER_GROUP*ELEM_W-1:0] b_g_flat,
    input  logic [TAG_W-1:0]                   tag_g_in,
    output logic                               out_valid_g,
    input  logic                               out_ready_g,
    output logic signed [SUM_W-1:0]            sum_g_out,
    output logic [TAG_W-1:0]                   tag_g_out
);

    localparam int OCC_W = $clog2(OUT_FIFO_DEPTH + 1);
    localparam int INF_W = $clog2(CORE_LATENCY + 1);

    logic [OCC_W-1:0] fifo_occ;
    logic [INF_W-1:0] inflight;
    logic [OCC_W:0]   total_pending;

    logic                    in_fire;
    logic                    core_out_valid;
    logic signed [SUM_W-1:0] core_sum;
    logic [TAG_W-1:0]        core_tag;

    logic fifo_in_ready;
    logic [SUM_W+TAG_W-1:0] fifo_in_data;
    logic [SUM_W+TAG_W-1:0] fifo_out_data;
    logic fifo_push;
    logic fifo_pop;

    assign total_pending = fifo_occ + inflight;
    assign in_ready_g    = (!rst) && (total_pending < OUT_FIFO_DEPTH);
    assign in_fire       = in_valid_g && in_ready_g && (!rst);

    dot16_pipe #(
        .LANES_PER_GROUP(LANES_PER_GROUP),
        .ELEM_W(ELEM_W),
        .TAG_W(TAG_W),
        .SUM_W(SUM_W),
        .CORE_LATENCY(CORE_LATENCY)
    ) u_dot16_pipe (
        .clk      (clk),
        .rst      (rst),
        .in_fire  (in_fire),
        .a_flat_in(a_g_flat),
        .b_flat_in(b_g_flat),
        .tag_in   (tag_g_in),
        .out_valid(core_out_valid),
        .sum_out  (core_sum),
        .tag_out  (core_tag)
    );

    assign fifo_in_data[SUM_W-1:0]      = core_sum;
    assign fifo_in_data[SUM_W +: TAG_W] = core_tag;

    rv_fifo #(
        .SUM_W(SUM_W),
        .TAG_W(TAG_W),
        .OUT_FIFO_DEPTH(OUT_FIFO_DEPTH)
    ) u_rv_fifo (
        .clk      (clk),
        .rst      (rst),
        .in_valid (core_out_valid),
        .in_ready (fifo_in_ready),
        .in_data  (fifo_in_data),
        .out_valid(out_valid_g),
        .out_ready(out_ready_g),
        .out_data (fifo_out_data)
    );

    assign sum_g_out = $signed(fifo_out_data[SUM_W-1:0]);
    assign tag_g_out = fifo_out_data[SUM_W +: TAG_W];

    assign fifo_push = core_out_valid && fifo_in_ready && (!rst);
    assign fifo_pop  = out_valid_g && out_ready_g && (!rst);

    always_ff @(posedge clk) begin
        if (rst) begin
            inflight <= '0;
            fifo_occ <= '0;
        end else begin
            case ({in_fire, core_out_valid})
                2'b10: inflight <= inflight + 1'b1;
                2'b01: inflight <= inflight - 1'b1;
                default: inflight <= inflight;
            endcase

            case ({fifo_push, fifo_pop})
                2'b10: fifo_occ <= fifo_occ + 1'b1;
                2'b01: fifo_occ <= fifo_occ - 1'b1;
                default: fifo_occ <= fifo_occ;
            endcase
        end
    end

endmodule
