module compute_top #(
    parameter int NUM_LANES = 32,
    parameter int LANE_WIDTH_BITS = 32,
    parameter int TAG_WIDTH_BITS = 16,
    parameter int MAX_INTERNAL_LATENCY_CYCLES = 24
) (
    input  logic                                   clk,
    input  logic                                   rst,
    input  logic                                   in_valid,
    output logic                                   in_ready,
    input  logic [NUM_LANES*LANE_WIDTH_BITS-1:0]  in_data,
    input  logic [NUM_LANES-1:0]                  in_keep,
    input  logic [TAG_WIDTH_BITS-1:0]             in_tag,
    output logic                                   out_valid,
    input  logic                                   out_ready,
    output logic [NUM_LANES*LANE_WIDTH_BITS-1:0]  out_data,
    output logic [$clog2(NUM_LANES+1)-1:0]        out_count,
    output logic [TAG_WIDTH_BITS-1:0]             out_tag
);

    localparam int DATA_W  = NUM_LANES * LANE_WIDTH_BITS;
    localparam int COUNT_W = $clog2(NUM_LANES + 1);

    logic [DATA_W-1:0]             out_data_reg;
    logic [COUNT_W-1:0]            out_count_reg;
    logic [TAG_WIDTH_BITS-1:0]     out_tag_reg;
    logic                          out_valid_reg;

    logic [DATA_W-1:0]             compact_data_comb;
    logic [COUNT_W-1:0]            compact_count_comb;

    logic                          out_fire;
    logic                          in_fire;

    always_comb begin
        logic [COUNT_W-1:0] wr_idx;

        compact_data_comb  = '0;
        compact_count_comb = '0;
        wr_idx             = '0;

        for (int i = 0; i < NUM_LANES; i++) begin
            if (in_keep[i]) begin
                compact_data_comb[wr_idx*LANE_WIDTH_BITS +: LANE_WIDTH_BITS] =
                    in_data[i*LANE_WIDTH_BITS +: LANE_WIDTH_BITS];
                wr_idx = wr_idx + 1'b1;
            end
        end

        compact_count_comb = wr_idx;
    end

    assign in_ready = (!rst) && (!out_valid_reg || out_ready);
    assign in_fire  = in_valid && in_ready;
    assign out_fire = out_valid_reg && out_ready && (!rst);

    always_ff @(posedge clk) begin
        if (rst) begin
            out_valid_reg <= 1'b0;
        end else begin
            if (in_fire) begin
                out_data_reg  <= compact_data_comb;
                out_count_reg <= compact_count_comb;
                out_tag_reg   <= in_tag;
                out_valid_reg <= 1'b1;
            end else if (out_fire) begin
                out_valid_reg <= 1'b0;
            end
        end
    end

    assign out_valid = out_valid_reg && (!rst);
    assign out_data  = out_data_reg;
    assign out_count = out_count_reg;
    assign out_tag   = out_tag_reg;

endmodule
