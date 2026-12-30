// One 64-row beamforming projection. The public controller owns command
// selection. A local group owns its write packet and accumulation tokens.
module cp_p3_beam_engine #(
    parameter int WORDS=32
) (
    input logic clk, rst, launch, clear,
    input logic load, vector_select,
    input logic [5:0] row,
    input logic [$clog2(WORDS)-1:0] word_index,
    input logic [255:0] payload,
    output logic busy, done,
    input logic snapshot,
    input logic [5:0] read_row,
    output logic signed [47:0] scalar,
    input logic [2:0] scan_row,
    output logic [383:0] scan_data
);
    localparam int AW=$clog2(WORDS);
    logic issuing;
    logic [AW-1:0] index;
    logic [6:0] tail;
    logic start_fresh;
    wire terminal = issuing && index == AW'(WORDS-1);
    // Launch at L issues word zero at L+1. First commit L+8, last L+WORDS+7.
    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 0; done <= 0; issuing <= 0; tail <= '0; index <= '0;
        end else begin
            tail <= {tail[5:0],terminal};
            if (launch) begin
                busy <= 1; done <= 0; index <= '0; issuing <= 1;
                start_fresh <= clear || !done;
            end else if (issuing) begin
                if (terminal) issuing <= 0;
                else index <= index + 1'b1;
            end
            if (tail[6]) begin busy <= 0; done <= 1; end
        end
    end

    // Separate the busy-qualified load admission from BRAM write enable.
    // The bypass is only needed for word zero loaded alongside a launch.
    logic [255:0] vector_data;
    logic input_valid, first;
    if (WORDS>1) begin : g_vector
        (* ram_style="block" *) logic [255:0] memory [0:WORDS-1];
        logic [AW-1:0] addr;
        logic [255:0] data, rd;
        logic wr, bypass;
        wire capture = load && vector_select && !busy;
        always_ff @(posedge clk) begin
            wr <= !rst && capture;
            if (capture) begin addr <= word_index; data <= payload; end
            if (wr) memory[addr] <= data;
            if (issuing) rd <= memory[index];
            bypass <= issuing && wr && addr == '0;
            input_valid <= !rst && issuing;
            first <= (index=='0) && start_fresh;
        end
        assign vector_data = bypass ? data : rd;
    end
    wire [8*257-1:0] vector_groups;
    wire [7:0] valid_groups;
    cp_operand_broadcast #(.WORD_W(257),.GROUPS(8)) u_distribute (
        .clk, .rst, .in_valid(input_valid), .in_word({first,vector_data}),
        .group_valid(valid_groups), .group_words(vector_groups)
    );

    logic [2:0] held_group;
    logic signed [47:0] candidates [8];
    always_ff @(posedge clk) if (snapshot) held_group <= read_row[5:3];
    assign scalar = candidates[held_group];

    for (genvar g=0;g<8;g++) begin : g_tile
        wire capture = load && !vector_select && row[5:3]==3'(g) && !busy;
        logic [255:0] data;
        logic [AW-1:0] addr;
        logic [7:0] wr;
        (* equivalent_register_removal="no" *) logic [AW-1:0] read_addr;
        (* equivalent_register_removal="no", shreg_extract="no" *) logic [4:0] valid_q;
        (* equivalent_register_removal="no", shreg_extract="no" *) logic [4:0] first_q;
        always_ff @(posedge clk) begin
            if (capture) begin addr <= word_index; data <= payload; end
            if (rst || !issuing) read_addr <= '0;
            else read_addr <= read_addr+1'b1;
            valid_q <= rst ? '0 : {valid_q[3:0],valid_groups[g]};
            first_q <= {first_q[3:0],vector_groups[257*g+256]};
        end
        (* use_dsp="no" *) logic signed [47:0] sums [8];
        for (genvar j=0;j<8;j++) begin : g_bank
            (* ram_style="block" *) logic [255:0] memory [0:WORDS-1];
            logic [255:0] rd, aligned;
            logic bypass;
            logic signed [35:0] partial;
            always_ff @(posedge clk) begin
                wr[j] <= !rst && capture && row[2:0]==3'(j);
                if (wr[j]) memory[addr] <= data;
                if (issuing) rd <= memory[read_addr];
                bypass <= issuing && wr[j] && addr == '0;
                aligned <= bypass ? data : rd;
            end
            cp_p2_gru_dot16 u_reduce (
                .clk, .vector_word(vector_groups[g*257+:256]), .weight_word(aligned), .partial
            );
            always_ff @(posedge clk)
                if (valid_q[4]) sums[j] <= (first_q[4] ? 48'sd0 : sums[j]) + 48'($signed(partial));
        end
        // Independent scalar and combination selectors. A stalled scalar
        // response cannot block the combination pass or alter its row index.
        always_ff @(posedge clk) begin
            if (snapshot) candidates[g] <= sums[read_row[2:0]];
            scan_data[48*g+:48] <= sums[scan_row];
        end
    end
    if (WORDS!=32 && WORDS!=64) initial $fatal(1,"Unsupported beamforming K");
endmodule
