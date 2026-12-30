module state_loader #(
    parameter int M       = 32,
    parameter int K       = 128,
    parameter int LANES   = 8,
    parameter int BLOCKS  = 16,
    parameter int ROW_W   = 8,
    parameter int BLOCK_W = 8,
    parameter int ELEM_W  = 16
) (
    input  logic                                          clk,
    input  logic                                          rst,
    input  logic                                          accept_load_pulse,
    input  logic                                          load_matrix,
    input  logic [ROW_W-1:0]                              load_row,
    input  logic [BLOCK_W-1:0]                            load_block,
    input  logic [LANES*ELEM_W-1:0]                       load_data,
    input  logic [((BLOCKS>1)?$clog2(BLOCKS):1)-1:0]      reduce_block_idx,
    output logic [M*LANES*ELEM_W-1:0]                     w_block_rows,
    output logic [LANES*ELEM_W-1:0]                       x_block
);

    localparam int ROW_WORD_W = LANES * ELEM_W;

    logic [ROW_WORD_W-1:0] weight_mem [0:M-1][0:BLOCKS-1];
    logic [ROW_WORD_W-1:0] vector_mem [0:BLOCKS-1];

    integer r;
    always_ff @(posedge clk) begin
        if (rst) begin
            // Memory contents are unspecified after reset per contract.
        end else if (accept_load_pulse) begin
            if (load_matrix) begin
                weight_mem[load_row][load_block] <= load_data;
            end else begin
                vector_mem[load_block] <= load_data;
            end
        end
    end

    always_comb begin
        for (r = 0; r < M; r = r + 1) begin
            w_block_rows[r*ROW_WORD_W +: ROW_WORD_W] = weight_mem[r][reduce_block_idx];
        end
        x_block = vector_mem[reduce_block_idx];
    end

endmodule
