module score_pipeline_core #(
    parameter int LANES = 96,
    parameter int HEADS = 4,
    parameter int ELEM_WIDTH = 16,
    parameter int PRODUCT_WIDTH = 32,
    parameter int SUM_WIDTH = 48,
    parameter int TAG_WIDTH = 16,
    parameter int PIPELINE_LATENCY_CYCLES = 10
) (
    input  logic                              clk,
    input  logic                              rst,
    input  logic                              in_valid,
    input  logic [LANES*ELEM_WIDTH-1:0]       q_flat,
    input  logic [HEADS*LANES*ELEM_WIDTH-1:0] keys_flat,
    input  logic [TAG_WIDTH-1:0]              in_tag,
    output logic                              out_valid,
    output logic [HEADS*SUM_WIDTH-1:0]        out_sums,
    output logic [TAG_WIDTH-1:0]              out_tag
);

    logic [LANES*ELEM_WIDTH-1:0]       q_s0;
    logic [HEADS*LANES*ELEM_WIDTH-1:0] keys_s0;

    logic [PIPELINE_LATENCY_CYCLES-1:0] valid_pipe;
    logic [TAG_WIDTH-1:0]               tag_pipe [0:PIPELINE_LATENCY_CYCLES-1];

    logic signed [SUM_WIDTH-1:0] head_sum [0:HEADS-1];
    logic [HEADS*SUM_WIDTH-1:0]   out_sums_reg;

    integer i;
    integer h;

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_pipe <= '0;
        end else begin
            // S0 capture
            q_s0    <= q_flat;
            keys_s0 <= keys_flat;

            // Valid/tag ownership shift
            valid_pipe[0] <= in_valid;
            tag_pipe[0]   <= in_tag;
            for (i = 1; i < PIPELINE_LATENCY_CYCLES; i = i + 1) begin
                valid_pipe[i] <= valid_pipe[i-1];
                tag_pipe[i]   <= tag_pipe[i-1];
            end

            // S9 pack/register output sums
            for (h = 0; h < HEADS; h = h + 1) begin
                out_sums_reg[h*SUM_WIDTH +: SUM_WIDTH] <= head_sum[h];
            end
        end
    end

    assign out_valid = valid_pipe[PIPELINE_LATENCY_CYCLES-1];
    assign out_tag   = tag_pipe[PIPELINE_LATENCY_CYCLES-1];
    assign out_sums  = out_sums_reg;

    genvar gh;
    generate
        for (gh = 0; gh < HEADS; gh = gh + 1) begin : g_heads
            dot_head_engine96 #(
                .LANES(LANES),
                .ELEM_WIDTH(ELEM_WIDTH),
                .PRODUCT_WIDTH(PRODUCT_WIDTH),
                .SUM_WIDTH(SUM_WIDTH)
            ) u_dot_head_engine96 (
                .clk(clk),
                .q_head_flat(q_s0),
                .k_head_flat(keys_s0[gh*LANES*ELEM_WIDTH +: LANES*ELEM_WIDTH]),
                .sum_out(head_sum[gh])
            );
        end
    endgenerate

endmodule
