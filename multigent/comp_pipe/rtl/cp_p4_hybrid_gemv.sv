// 128 concurrent rows x 8 products/cycle. A launch at T issues groups
// 0..127 at T+2..T+129. Each issue commits seven edges later. Done
// coincides with the final accumulation at T+136.
module cp_p4_hybrid_gemv #(
    parameter int GEMV_ROWS=128, GEMV_LANES=8, GEMV_K=1024,
    parameter int K_MAX_SUPPORTED=2048
) (
    input logic clk,rst,load_valid,load_operand_sel,
    input logic [$clog2(GEMV_ROWS)-1:0] load_row_idx,
    input logic [$clog2(K_MAX_SUPPORTED/GEMV_LANES)-1:0] load_addr_step,
    input logic [511:0] load_data_word,
    input logic start_pulse,clear_accum,read_req_valid,
    input logic [$clog2(GEMV_ROWS)-1:0] read_row_idx,
    output logic signed [47:0] read_data_s48,
    output logic read_data_valid,busy,done_pulse,error_sticky
);
    localparam int BLOCKS=GEMV_K/GEMV_LANES;
    localparam int AB=$clog2(BLOCKS);
    localparam int GROUP_SIZE=8, GROUPS=GEMV_ROWS/GROUP_SIZE;
    localparam int PHASE_W=$clog2(BLOCKS+8);
    logic [PHASE_W-1:0] phase;
    (* max_fanout=32 *) logic [AB-1:0] read_addr;
    (* max_fanout=32 *) logic issue;
    logic valid, first, initialize, invalid;
    wire accept=start_pulse && !busy;
    wire write=load_valid && !busy && load_addr_step < (AB+1)'(BLOCKS);

    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 0;
            done_pulse <= 0;
            error_sticky <= 0;
            invalid <= 1;
            phase <= 0;
            read_addr <= 0;
            issue <= 0;
            valid <= 0;
        end else begin
            if ((start_pulse || load_valid) && busy) error_sticky <= 1;
            done_pulse <= 0;
            valid <= issue;
            first <= initialize && read_addr==0;
            issue <= busy && phase < PHASE_W'(BLOCKS);
            if (accept) begin
                busy <= 1;
                phase <= 0;
                read_addr <= 0;
                initialize <= clear_accum || invalid;
                invalid <= 0;
            end else if (busy) begin
                if (issue) read_addr <= read_addr+1'b1;
                if (phase==PHASE_W'(BLOCKS+7)) begin
                    busy <= 0;
                    done_pulse <= 1;
                end else phase <= phase+1'b1;
            end
        end
    end

    // Vector and weight write buffers commit at T+1 even when the last
    // load is paired with start at T. The first read observes that write.
    logic wr_x;
    logic [AB-1:0] x_addr;
    logic [127:0] x_data;
    wire [127:0] x_read;
    always_ff @(posedge clk) begin
        wr_x <= !rst && write && load_operand_sel;
        if (write && load_operand_sel) begin
            x_addr <= load_addr_step[AB-1:0];
            x_data <= load_data_word[127:0];
        end
    end
    (* keep_hierarchy="yes" *) cp_p4_hybrid_bank #(.BLOCKS(BLOCKS)) x_bank(
        .clk, .wr(wr_x), .rd(issue), .write_addr(x_addr), .read_addr, .data(x_data), .word(x_read));

    wire [GROUPS*129-1:0] copies;
    wire [GROUPS-1:0] group_valid;
    cp_operand_broadcast #(.WORD_W(129),.GROUPS(GROUPS)) broadcast(
        .clk,.rst,.in_valid(valid),.in_word({first,x_read}),
        .group_valid,.group_words(copies));

    wire [GEMV_ROWS*48-1:0] sums;
    for (genvar g=0;g<GROUPS;g++) begin : group
        localparam int BASE=g*GROUP_SIZE;
        wire wr_group=write && !load_operand_sel && load_row_idx[6:3]==4'(g);
        logic [127:0] load_q;
        logic [AB-1:0] address_q;
        logic [4:0] valid_pipe,first_pipe;
        always_ff @(posedge clk) begin
            if (wr_group) begin
                load_q <= load_data_word[127:0];
                address_q <= load_addr_step[AB-1:0];
            end
            valid_pipe <= rst ? '0 : {valid_pipe[3:0], group_valid[g]};
            first_pipe <= {first_pipe[3:0], copies[129*g+128]};
        end
        for (genvar i=0;i<GROUP_SIZE;i++) begin : row
            logic wr;
            wire [127:0] weights;
            logic [127:0] weights_q;
            always_ff @(posedge clk) begin
                wr <= !rst && wr_group && load_row_idx[2:0]==3'(i);
                weights_q <= weights;
            end
            (* keep_hierarchy="yes" *) cp_p4_hybrid_bank #(.BLOCKS(BLOCKS)) w_bank(
                .clk,.wr,.rd(issue),.write_addr(address_q),.read_addr,.data(load_q),.word(weights));
            cp_p4_hybrid_row dot(.clk,.weights(weights_q),.vector(copies[129*g+:128]),
                .commit(valid_pipe[4]),.first(first_pipe[4]),.result(sums[48*(BASE+i)+:48]));
        end
    end

    // The top reserves a response slot before issuing. Paired requests
    // sample two consecutive rows and return both values in issue order.
    wire selected_valid;
    wire [47:0] selected;
    cp_indexed_readout #(.ROWS(GEMV_ROWS),.COLS(1),.TILE_ROWS(4),.TILE_COLS(1),.WORD_W(48))
        select_row(.clk,.rst,.in_valid(read_req_valid),.in_row(read_row_idx),.in_col(1'b0),
                   .in_words(sums),.out_valid(selected_valid),.out_word(selected));
    always_ff @(posedge clk) begin
        read_data_valid <= !rst && selected_valid;
        read_data_s48 <= selected;
    end
    if (GEMV_ROWS!=128 || GEMV_LANES!=8 || GEMV_K!=1024)
        initial $fatal(1, "Unsupported hybrid vector geometry");
endmodule
