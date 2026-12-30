// An engine owns 64 independent 256-bit synchronous weight banks, one local
// copy of the shared vector, and 64 independent signed 48-bit running sums.
// No backpressure is needed inside a job. Readout holds an independent snapshot.
module cp_p2_lstm_engine #(
    parameter int ROWS=64,
    parameter int BLOCKS=32,
    parameter int GROUP_ROWS=8
) (
    input logic clk, rst, launch,
    input logic weight_cmd, vector_cmd,
    input logic [$clog2(ROWS)-1:0] load_row,
    input logic [$clog2(BLOCKS)-1:0] load_word,
    input logic [255:0] load_payload,
    output logic busy, done,
    input logic snapshot,
    input logic [$clog2(ROWS)-1:0] read_row,
    output logic signed [47:0] read_value
);
    localparam int AW=$clog2(BLOCKS), GROUPS=ROWS/GROUP_ROWS;
    localparam int GW=$clog2(GROUP_ROWS);
    typedef logic [$clog2(GROUPS)-1:0] read_group_t;
    logic issuing;
    logic [AW-1:0] k;
    logic [7:0] final_word;
    wire terminal = issuing && k == AW'(BLOCKS-1);

    // Launch at S. Issue blocks 0..31 on S+1..S+32, after any load
    // accepted on S has been captured. Last result commits at S+40.
    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done <= 1'b0;
            issuing <= 1'b0;
            k <= '0;
            final_word <= '0;
        end else begin
            final_word <= {final_word[6:0],terminal};
            if (launch) begin
                busy <= 1'b1;
                done <= 1'b0;
                issuing <= 1'b1;
                k <= '0;
            end else if (issuing) begin
                if (terminal)
                    issuing <= 1'b0;
                else
                    k <= k + 1'b1;
            end
            if (final_word[7]) begin
                busy <= 1'b0;
                done <= 1'b1;
            end
        end
    end

    // The shared vector is replicated per engine to permit different starts.
    // A registered write and a synchronous read never compete on a legal job.
    logic [255:0] vector_q;
    logic vector_valid, vector_first;
    if (BLOCKS > 1) begin : g_vector_bank
        (* ram_style = "block" *) logic [255:0] mem [0:BLOCKS-1];
        logic [AW-1:0] wr_addr, rd_addr;
        logic [255:0] wr_data;
        logic wr, rd;
        always_ff @(posedge clk) begin
            wr <= !rst && vector_cmd;
            if (vector_cmd) begin
                wr_addr <= load_word;
                wr_data <= load_payload;
            end
            rd <= !rst && issuing;
            rd_addr <= k;
            if (wr)
                mem[wr_addr] <= wr_data;
            else if (rd)
                vector_q <= mem[rd_addr];
            vector_valid <= !rst && rd;
            vector_first <= rd_addr == 0;
        end
    end

    logic [GROUPS*257-1:0] local_vectors;
    logic [GROUPS-1:0] local_valid;
    cp_operand_broadcast #(.WORD_W(257), .GROUPS(GROUPS)) u_broadcast (
        .clk, .rst, .in_valid(vector_valid), .in_word({vector_first,vector_q}),
        .group_valid(local_valid), .group_words(local_vectors)
    );

    logic signed [47:0] leaf [0:GROUPS-1];
    logic [$clog2(GROUPS)-1:0] read_group;
    always_ff @(posedge clk)
        if (snapshot) read_group <= read_row[$clog2(ROWS)-1:GW];
    assign read_value = leaf[read_group];

    for (genvar g=0; g<GROUPS; g++) begin : g_group
        // A local busy bit qualifies only this engine's loads at admission.
        // Only these registers feed RAM write ports on the commit edge.
        wire capture = weight_cmd && !busy &&
                       read_group_t'(load_row >> GW) == read_group_t'(g);
        logic [GROUP_ROWS-1:0] wr;
        logic [255:0] wr_data;
        logic [AW-1:0] wr_addr;
        (* keep = "yes", equivalent_register_removal = "no" *) logic [AW-1:0] rd_addr;
        logic rd;
        always_ff @(posedge clk) begin
            if (capture) begin
                wr_data <= load_payload;
                wr_addr <= load_word;
            end
            rd <= !rst && issuing;
            rd_addr <= k;
        end

        // The first valid dot product logically adds into a zero sum.
        // No old sum is observable after launch and before completion.
        logic [4:0] valid_pipe, first_pipe;
        always_ff @(posedge clk) begin
            valid_pipe <= rst ? '0 : {valid_pipe[3:0],local_valid[g]};
            first_pipe <= {first_pipe[3:0],local_vectors[g*257+256]};
        end
        logic signed [47:0] sum [0:GROUP_ROWS-1];
        for (genvar j=0; j<GROUP_ROWS; j++) begin : g_row
            (* ram_style = "block" *) logic [255:0] bank [0:BLOCKS-1];
            logic [255:0] ram_q, aligned;
            always_ff @(posedge clk) begin
                wr[j] <= !rst && capture && load_row[GW-1:0] == GW'(j);
                if (wr[j])
                    bank[wr_addr] <= wr_data;
                else if (rd)
                    ram_q <= bank[rd_addr];
                aligned <= ram_q;
            end
            cp_p2_lstm_row u_row (
                .clk, .weight(aligned), .vector(local_vectors[g*257+:256]),
                .commit(valid_pipe[4]), .first(first_pipe[4]), .sum(sum[j])
            );
        end
        // One reserved scalar response. All eight local candidates are
        // sampled on the request edge, preserving a simultaneous restart.
        always_ff @(posedge clk)
            if (snapshot) leaf[g] <= sum[read_row[GW-1:0]];
    end
    if (BLOCKS < 2 || ROWS % GROUP_ROWS != 0 || GROUPS < 2 ||
        GROUP_ROWS < 2 || (GROUP_ROWS & (GROUP_ROWS-1)) != 0)
        initial $fatal(1,"Unsupported LSTM projection geometry");
endmodule

module cp_p2_lstm_row (
    input logic clk, commit, first,
    input logic [255:0] weight, vector,
    output logic signed [47:0] sum
);
    (* use_dsp = "yes" *) logic signed [31:0] product [0:15];
    (* use_dsp = "no" *) logic signed [32:0] pair_sum [0:7];
    (* use_dsp = "no" *) logic signed [33:0] quad_sum [0:3];
    (* use_dsp = "no" *) logic signed [34:0] half_sum [0:1];
    (* use_dsp = "no" *) logic signed [35:0] word_sum;
    (* use_dsp = "no" *) logic signed [47:0] accumulator;
    for (genvar i=0; i<16; i++) begin : g_mul
        always_ff @(posedge clk)
            product[i] <= $signed(weight[i*16+:16]) * $signed(vector[i*16+:16]);
    end
    for (genvar i=0; i<8; i++) begin : g_pair
        always_ff @(posedge clk)
            pair_sum[i] <= 33'(product[2*i]) + 33'(product[2*i+1]);
    end
    for (genvar i=0; i<4; i++) begin : g_quad
        always_ff @(posedge clk)
            quad_sum[i] <= 34'(pair_sum[2*i]) + 34'(pair_sum[2*i+1]);
    end
    for (genvar i=0; i<2; i++) begin : g_half
        always_ff @(posedge clk)
            half_sum[i] <= 35'(quad_sum[2*i]) + 35'(quad_sum[2*i+1]);
    end
    always_ff @(posedge clk) begin
        word_sum <= 36'(half_sum[0]) + 36'(half_sum[1]);
        if (commit)
            accumulator <= (first ? 48'sd0 : accumulator) + 48'(word_sum);
    end
    assign sum = accumulator;
endmodule
