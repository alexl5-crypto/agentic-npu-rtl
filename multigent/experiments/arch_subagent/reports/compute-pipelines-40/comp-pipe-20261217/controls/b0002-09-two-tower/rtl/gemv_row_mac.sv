module gemv_row_mac #(
    parameter int LANES_PER_WORD     = 16,
    parameter int K_WORDS            = 64,
    parameter int GEMV_DATA_W        = 256,
    parameter int ACC_W              = 48,
    parameter int REDUCE_PIPE_STAGES = 5
) (
    input  logic                       clk,
    input  logic                       rst,
    input  logic                       w_wr_en,
    input  logic [$clog2(K_WORDS)-1:0] w_wr_addr,
    input  logic [GEMV_DATA_W-1:0]     w_wr_data,
    input  logic                       w_rd_en,
    input  logic [$clog2(K_WORDS)-1:0] w_rd_addr,
    input  logic [GEMV_DATA_W-1:0]     vec_word,
    input  logic                       step_valid,
    input  logic                       sum_clear,
    output logic                       accum_valid_out,
    output logic signed [ACC_W-1:0]    accum_value
);

    (* ram_style = "block" *) logic [GEMV_DATA_W-1:0] weight_mem [0:K_WORDS-1];
    logic [GEMV_DATA_W-1:0] weight_rd_data;

    logic signed [15:0] w_lane [0:15];
    logic signed [15:0] v_lane [0:15];
    logic signed [31:0] prod_lane [0:15];

    logic signed [16*32-1:0] prod_bus;

    logic reduce_valid;
    logic signed [39:0] reduce_sum;
    logic signed [ACC_W-1:0] reduce_sum_ext;

    logic signed [ACC_W-1:0] accum_reg;

    always_ff @(posedge clk) begin
        if (w_wr_en) begin
            weight_mem[w_wr_addr] <= w_wr_data;
        end
        if (w_rd_en) begin
            weight_rd_data <= weight_mem[w_rd_addr];
        end
    end

    genvar i;
    generate
        for (i = 0; i < 16; i++) begin : g_lane
            always_comb begin
                w_lane[i] = $signed(weight_rd_data[(i*16) +: 16]);
                v_lane[i] = $signed(vec_word[(i*16) +: 16]);
                prod_lane[i] = w_lane[i] * v_lane[i];
                prod_bus[(i*32) +: 32] = prod_lane[i];
            end
        end
    endgenerate

    lane_reduce16 #(
        .REDUCE_PIPE_STAGES(REDUCE_PIPE_STAGES)
    ) u_reduce (
        .clk(clk),
        .rst(rst),
        .in_valid(step_valid),
        .prod_lanes(prod_bus),
        .out_valid(reduce_valid),
        .out_sum(reduce_sum)
    );

    always_comb begin
        reduce_sum_ext = {{(ACC_W-40){reduce_sum[39]}}, reduce_sum};
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            accum_reg        <= '0;
            accum_valid_out  <= 1'b0;
        end else begin
            accum_valid_out <= 1'b0;

            if (sum_clear) begin
                accum_reg <= '0;
            end

            if (reduce_valid) begin
                accum_reg       <= accum_reg + reduce_sum_ext;
                accum_valid_out <= 1'b1;
            end
        end
    end

    assign accum_value = accum_reg;

endmodule
