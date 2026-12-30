module gemv_engine #(
    parameter int M      = 32,
    parameter int LANES  = 8,
    parameter int ELEM_W = 16,
    parameter int OUT_W  = 48,
    parameter int BLOCKS = 16
) (
    input  logic                                     clk,
    input  logic                                     rst,
    input  logic                                     accept_start_pulse,
    input  logic                                     state_reduce,
    input  logic [M*LANES*ELEM_W-1:0]               w_block_rows,
    input  logic [LANES*ELEM_W-1:0]                 x_block,
    output logic [((BLOCKS>1)?$clog2(BLOCKS):1)-1:0] reduce_block_idx,
    output logic                                     engine_reduce_done,
    output logic signed [M*OUT_W-1:0]               accum_results
);

    localparam int ROW_WORD_W = LANES * ELEM_W;
    localparam int REDUCE_W   = (BLOCKS > 1) ? $clog2(BLOCKS) : 1;

    logic signed [OUT_W-1:0] accum [0:M-1];

    function automatic logic signed [OUT_W-1:0] dot_lanes(
        input logic [ROW_WORD_W-1:0] w_word,
        input logic [ROW_WORD_W-1:0] x_word
    );
        logic signed [OUT_W-1:0] lane_sum;
        logic signed [ELEM_W-1:0] w_lane;
        logic signed [ELEM_W-1:0] x_lane;
        logic signed [(2*ELEM_W)-1:0] prod;
        integer l;
        begin
            lane_sum = '0;
            for (l = 0; l < LANES; l = l + 1) begin
                w_lane = $signed(w_word[l*ELEM_W +: ELEM_W]);
                x_lane = $signed(x_word[l*ELEM_W +: ELEM_W]);
                prod   = w_lane * x_lane;
                lane_sum = lane_sum + $signed(prod);
            end
            dot_lanes = lane_sum;
        end
    endfunction

    integer r;
    always_ff @(posedge clk) begin
        if (rst) begin
            reduce_block_idx <= '0;
            for (r = 0; r < M; r = r + 1) begin
                accum[r] <= '0;
            end
        end else if (accept_start_pulse) begin
            reduce_block_idx <= '0;
            for (r = 0; r < M; r = r + 1) begin
                accum[r] <= '0;
            end
        end else if (state_reduce) begin
            for (r = 0; r < M; r = r + 1) begin
                accum[r] <= accum[r] + dot_lanes(
                    w_block_rows[r*ROW_WORD_W +: ROW_WORD_W],
                    x_block
                );
            end
            if (reduce_block_idx == REDUCE_W'(BLOCKS-1)) begin
                reduce_block_idx <= '0;
            end else begin
                reduce_block_idx <= reduce_block_idx + 1'b1;
            end
        end
    end

    assign engine_reduce_done = state_reduce && (reduce_block_idx == REDUCE_W'(BLOCKS-1)) && !rst;

    genvar g;
    generate
        for (g = 0; g < M; g = g + 1) begin : GEN_PACK
            assign accum_results[g*OUT_W +: OUT_W] = accum[g];
        end
    endgenerate

endmodule
