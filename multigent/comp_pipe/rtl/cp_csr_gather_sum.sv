// An unstalled banked gather and signed reduction, with one batch accepted per edge.
// Reserve retirement capacity before issue. Memory lookup responses are combinational
// from the registered address buses. Inactive lanes have no arithmetic contribution.
module cp_csr_gather_sum #(
    parameter int LANES = 4,
    parameter int NZ_ADDR_W = 9,
    parameter int COL_W = 8,
    parameter int DATA_W = 16,
    parameter int ACC_W = 48,
    parameter int META_W = 7
) (
    input  logic                       clk,
    input  logic                       rst,
    input  logic                       in_valid,
    input  logic [LANES-1:0]           in_lane_valid,
    input  logic [LANES*NZ_ADDR_W-1:0] in_nz_addr,
    input  logic [META_W-1:0]          in_meta,
    output logic [LANES*NZ_ADDR_W-1:0] nz_addr,
    input  logic [LANES*COL_W-1:0]     nz_col,
    input  logic [LANES*DATA_W-1:0]    nz_value,
    output logic [LANES*COL_W-1:0]     x_addr,
    input  logic [LANES*DATA_W-1:0]    x_value,
    output logic                       out_valid,
    output logic [META_W-1:0]          out_meta,
    output logic signed [ACC_W-1:0]    out_sum
);
    localparam int LEVELS = $clog2(LANES);
    localparam int LEAVES = 1 << LEVELS;
    localparam int PRODUCT_W = 2 * DATA_W;
    localparam int STAGES = 4 + LEVELS;

    logic [STAGES-1:0] valid_pipe;
    logic [META_W-1:0] meta_pipe [STAGES];
    logic [LANES-1:0] addr_mask, x_mask;
    logic signed [DATA_W-1:0] nz_data [LANES];
    logic signed [DATA_W-1:0] operand_nz [LANES], operand_x [LANES];
    (* use_dsp = "yes" *) logic signed [PRODUCT_W-1:0] product [LANES];

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_pipe <= '0;
        end else begin
            valid_pipe <= {valid_pipe[STAGES-2:0], in_valid};
        end
        meta_pipe[0] <= in_meta;
        for (int n = 1; n < STAGES; n++) begin
            meta_pipe[n] <= meta_pipe[n-1];
        end

        nz_addr <= in_nz_addr;
        addr_mask <= in_lane_valid;
        x_mask <= addr_mask;
        for (int lane = 0; lane < LANES; lane++) begin
            x_addr[lane*COL_W +: COL_W] <= addr_mask[lane] ? nz_col[lane*COL_W +: COL_W] : '0;
            nz_data[lane] <= addr_mask[lane] ? $signed(nz_value[lane*DATA_W +: DATA_W]) : '0;
            operand_nz[lane] <= nz_data[lane];
            operand_x[lane] <= x_mask[lane] ? $signed(x_value[lane*DATA_W +: DATA_W]) : '0;
            product[lane] <= operand_nz[lane] * operand_x[lane];
        end
    end

    logic signed [ACC_W-1:0] leaf [LEAVES];
    for (genvar lane = 0; lane < LEAVES; lane++) begin : g_leaf
        if (lane < LANES) begin : g_present
            assign leaf[lane] = {{(ACC_W-PRODUCT_W){product[lane][PRODUCT_W-1]}}, product[lane]};
        end else begin : g_padding
            assign leaf[lane] = '0;
        end
    end

    for (genvar level = 0; level < LEVELS; level++) begin : g_level
        (* use_dsp = "no" *) logic signed [ACC_W-1:0] sum [LEAVES >> (level+1)];
        for (genvar node = 0; node < (LEAVES >> (level+1)); node++) begin : g_node
            if (level == 0) begin : g_first
                always_ff @(posedge clk) sum[node] <= leaf[2*node] + leaf[2*node+1];
            end else begin : g_rest
                always_ff @(posedge clk)
                    sum[node] <= g_level[level-1].sum[2*node] + g_level[level-1].sum[2*node+1];
            end
        end
    end
    if (LEVELS == 0) begin : g_single
        assign out_sum = leaf[0];
    end else begin : g_multiple
        assign out_sum = g_level[LEVELS-1].sum[0];
    end
    assign out_meta = meta_pipe[STAGES-1];
    assign out_valid = valid_pipe[STAGES-1];
endmodule
