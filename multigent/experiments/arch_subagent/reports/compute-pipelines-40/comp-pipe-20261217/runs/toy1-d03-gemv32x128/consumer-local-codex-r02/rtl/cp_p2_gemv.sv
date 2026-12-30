// Resident-weight GEMV. Each row performs eight signed 16x16 products every
// issue cycle. The unstalled datapath owns all row accumulators until the last
// public response retires. Only requests for the read tree use FIFO credits.
module cp_p2_gemv #(
    parameter int ROWS = 32,
    parameter int BLOCKS = 16,
    parameter int GROUP_SIZE = 4
) (
    input  logic clk, rst,
    input  logic load_valid,
    output logic load_ready,
    input  logic load_matrix,
    input  logic [7:0] load_row, load_block,
    input  logic [127:0] load_data,
    input  logic start_valid,
    output logic start_ready,
    input  logic [15:0] job_tag,
    output logic busy,
    output logic out_valid,
    input  logic out_ready,
    output logic signed [47:0] out_value,
    output logic [7:0] out_row,
    output logic [15:0] out_job_tag
);
    localparam int BA = BLOCKS > 1 ? $clog2(BLOCKS) : 1;
    localparam int RA = ROWS > 1 ? $clog2(ROWS) : 1;
    localparam int GROUPS = (ROWS + GROUP_SIZE - 1) / GROUP_SIZE;
    localparam int ACC = 35 + $clog2(BLOCKS);
    logic [BA-1:0] issue_index;
    logic issuing, sending;
    logic [RA-1:0] request_row;
    logic [7:0] last_pipe;
    logic request_ready, tree_valid;
    logic [ACC-1:0] tree_data;
    logic [ROWS*ACC-1:0] sums;
    wire load = load_ready && load_valid;
    wire launch = start_ready && start_valid;
    wire send = sending && request_ready;
    wire pop = out_ready && out_valid;
    assign load_ready = !rst && !busy;
    assign start_ready = !rst && !busy && !load_valid;

    // Issue at t, RAM + broadcast at t+1, input at t+2, multiply at
    // t+3, product register at t+4, tree at t+5/6/7, accumulate at t+8.
    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            issuing <= 1'b0;
            issue_index <= '0;
            last_pipe <= '0;
            sending <= 1'b0;
            request_row <= '0;
            out_row <= '0;
        end else begin
            last_pipe <= {last_pipe[6:0], issuing && issue_index == BA'(BLOCKS-1)};
            if (launch) begin
                busy <= 1'b1;
                issuing <= 1'b1;
                issue_index <= '0;
                request_row <= '0;
                out_row <= '0;
                out_job_tag <= job_tag;
            end
            if (issuing) begin
                if (issue_index == BA'(BLOCKS-1))
                    issuing <= 1'b0;
                else
                    issue_index <= issue_index + 1'b1;
            end
            if (last_pipe[7])
                sending <= 1'b1;
            if (send) begin
                if (request_row == RA'(ROWS-1))
                    sending <= 1'b0;
                else
                    request_row <= request_row + 1'b1;
            end
            if (pop) begin
                if (out_row == 8'(ROWS-1))
                    busy <= 1'b0;
                else
                    out_row <= out_row + 1'b1;
            end
        end
    end

    // Loads commit one edge after acceptance. The earliest following start
    // can coincide with commit. The first read then occurs one edge later.
    (* ram_style = "distributed" *) logic [127:0] x_mem [0:BLOCKS-1];
    logic x_write;
    logic [BA-1:0] x_write_addr;
    logic [127:0] x_write_data, x_read;
    logic x_read_valid, x_first;
    always_ff @(posedge clk) begin
        x_write <= !rst && load && !load_matrix;
        if (load && !load_matrix) begin
            x_write_addr <= load_block[BA-1:0];
            x_write_data <= load_data;
        end
        if (x_write)
            x_mem[x_write_addr] <= x_write_data;
        x_read <= x_mem[issue_index];
        x_read_valid <= !rst && issuing;
        x_first <= issue_index == 0;
    end

    logic [GROUPS-1:0] group_valid;
    logic [GROUPS*129-1:0] vectors;
    cp_operand_broadcast #(.WORD_W(129), .GROUPS(GROUPS)) u_distribute (
        .clk, .rst, .in_valid(x_read_valid), .in_word({x_first,x_read}),
        .group_valid, .group_words(vectors)
    );

    for (genvar g = 0; g < GROUPS; g++) begin : g_rows
        localparam int BASE = g*GROUP_SIZE;
        localparam int N = (ROWS-BASE < GROUP_SIZE) ? ROWS-BASE : GROUP_SIZE;
        // Each consumer group owns both the local write data and its decoded
        // row enables. A different group can be loaded on the following edge.
        logic [N-1:0] write_rows;
        logic [127:0] write_data;
        logic [BA-1:0] write_addr;
        (* keep = "yes", equivalent_register_removal = "no" *)
        logic [BA-1:0] read_addr;
        wire selected = load && load_matrix &&
                        int'(load_row) >= BASE && int'(load_row) < BASE+N;
        always_ff @(posedge clk) begin
            if (selected) begin
                write_addr <= load_block[BA-1:0];
                write_data <= load_data;
            end
            read_addr <= issue_index;
        end

        // The accumulator is written only for a real token. The first token
        // overwrites its old value, so the wide datapath needs no reset.
        logic [5:0] valid_pipe, first_pipe;
        always_ff @(posedge clk) begin
            valid_pipe <= rst ? '0 : {valid_pipe[4:0],group_valid[g]};
            first_pipe <= {first_pipe[4:0],vectors[g*129+128]};
        end
        for (genvar j = 0; j < N; j++) begin : g_row
            (* ram_style = "distributed" *) logic [127:0] w_mem [0:BLOCKS-1];
            logic [127:0] w_read;
            always_ff @(posedge clk) begin
                write_rows[j] <= !rst && selected && load_row == 8'(BASE+j);
                if (write_rows[j])
                    w_mem[write_addr] <= write_data;
                w_read <= w_mem[read_addr];
            end
            cp_p2_gemv_row #(.ACC(ACC)) u_row (
                .clk, .weights(w_read), .vector(vectors[g*129+:128]),
                .commit(valid_pipe[5]), .first(first_pipe[5]),
                .result(sums[(BASE+j)*ACC+:ACC])
            );
        end
    end

    // Reserve a response before the fixed-latency read tree. A paused host
    // never stalls the MACs or changes an already-sampled row.
    cp_indexed_readout #(.ROWS(ROWS), .COLS(1), .WORD_W(ACC),
                         .TILE_ROWS(4), .TILE_COLS(1)) u_select (
        .clk, .rst, .in_valid(send), .in_row(request_row), .in_col(1'b0),
        .in_words(sums), .out_valid(tree_valid), .out_word(tree_data)
    );
    logic [ACC-1:0] reply;
    cp_credit_sink #(.DATA_W(ACC), .DEPTH(8)) u_replies (
        .clk, .rst, .reserve_valid(sending), .reserve_ready(request_ready),
        .result_valid(tree_valid), .result_data(tree_data),
        .out_valid, .out_ready, .out_data(reply)
    );
    assign out_value = {{(48-ACC){reply[ACC-1]}}, reply};
    if (ROWS < 1 || ROWS > 256 || BLOCKS < 1 || BLOCKS > 256 || GROUP_SIZE < 1)
        initial $fatal(1,"Unsupported resident GEMV geometry");
endmodule

module cp_p2_gemv_row #(parameter int ACC = 40) (
    input  logic clk,
    input  logic [127:0] weights, vector,
    input  logic commit, first,
    output logic signed [ACC-1:0] result
);
    logic signed [31:0] product_q [0:7];
    for (genvar k = 0; k < 8; k++) begin : g_product
        logic signed [15:0] a, b;
        (* use_dsp = "yes" *) logic signed [31:0] product;
        always_ff @(posedge clk) begin
            a <= weights[k*16+:16];
            b <= vector[k*16+:16];
            product <= a * b;
            product_q[k] <= product;
        end
    end
    (* use_dsp = "no" *) logic signed [32:0] level1 [0:3];
    (* use_dsp = "no" *) logic signed [33:0] level2 [0:1];
    (* use_dsp = "no" *) logic signed [34:0] level3;
    for (genvar i=0; i<4; i++) begin : g_pair
        always_ff @(posedge clk)
            level1[i] <= 33'(product_q[2*i]) + 33'(product_q[2*i+1]);
    end
    for (genvar i=0; i<2; i++) begin : g_quad
        always_ff @(posedge clk)
            level2[i] <= 34'(level1[2*i]) + 34'(level1[2*i+1]);
    end
    always_ff @(posedge clk) begin
        level3 <= 35'(level2[0]) + 35'(level2[1]);
        if (commit)
            result <= (first ? {ACC{1'b0}} : result) + {{(ACC-35){level3[34]}}, level3};
    end
endmodule
