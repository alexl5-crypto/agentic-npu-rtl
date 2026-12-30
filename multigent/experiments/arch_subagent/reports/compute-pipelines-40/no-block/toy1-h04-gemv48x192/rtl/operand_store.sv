module operand_store #(
    parameter int M = 48,
    parameter int K = 192,
    parameter int LANES = 8,
    parameter int BLOCKS = 24
) (
    input  logic                clk,
    input  logic                rst,
    input  logic                accept_load_i,
    input  logic                load_matrix_i,
    input  logic [7:0]          load_row_i,
    input  logic [7:0]          load_block_i,
    input  logic [127:0]        load_data_i,
    input  logic [4:0]          read_block_idx_i,
    output logic [M*128-1:0]    weights_block_o,
    output logic [127:0]        vector_block_o
);

    logic [127:0] weight_mem [0:M-1][0:BLOCKS-1];
    logic [127:0] vector_mem [0:BLOCKS-1];

    integer r;

    always_ff @(posedge clk) begin
        if (!rst && accept_load_i) begin
            if (load_matrix_i) begin
                weight_mem[load_row_i][load_block_i] <= load_data_i;
            end else begin
                vector_mem[load_block_i] <= load_data_i;
            end
        end
    end

    always_comb begin
        for (r = 0; r < M; r = r + 1) begin
            weights_block_o[r*128 +: 128] = weight_mem[r][read_block_idx_i];
        end
        vector_block_o = vector_mem[read_block_idx_i];
    end

endmodule
