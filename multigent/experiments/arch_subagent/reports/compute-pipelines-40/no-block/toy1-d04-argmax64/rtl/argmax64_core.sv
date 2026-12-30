module argmax64_core #(
    parameter int LANES = 64,
    parameter int ELEM_BITS = 16,
    parameter int TAG_BITS = 16,
    parameter int INDEX_BITS = 8
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         in_fire,
    input  logic [LANES*ELEM_BITS-1:0]   in_values_flat,
    input  logic [TAG_BITS-1:0]          in_tag,
    input  logic                         stall_in,
    output logic                         winner_valid,
    output logic signed [ELEM_BITS-1:0]  winner_max,
    output logic [INDEX_BITS-1:0]        winner_index,
    output logic [TAG_BITS-1:0]          winner_tag
);

    localparam int S1_LANES = LANES/2;
    localparam int S2_LANES = S1_LANES/2;
    localparam int S3_LANES = S2_LANES/2;
    localparam int S4_LANES = S3_LANES/2;
    localparam int S5_LANES = S4_LANES/2;
    localparam int S6_LANES = S5_LANES/2;

    typedef struct packed {
        logic signed [ELEM_BITS-1:0] val;
        logic [INDEX_BITS-1:0]       idx;
        logic [TAG_BITS-1:0]         tag;
    } tuple_t;

    tuple_t s0_data [0:LANES-1];
    tuple_t s1_data [0:S1_LANES-1];
    tuple_t s2_data [0:S2_LANES-1];
    tuple_t s3_data [0:S3_LANES-1];
    tuple_t s4_data [0:S4_LANES-1];
    tuple_t s5_data [0:S5_LANES-1];
    tuple_t s6_data [0:S6_LANES-1];

    logic s0_valid, s1_valid, s2_valid, s3_valid, s4_valid, s5_valid, s6_valid;

    function automatic tuple_t select_winner(input tuple_t a, input tuple_t b);
        tuple_t w;
        begin
            if (a.val > b.val) begin
                w = a;
            end else if (b.val > a.val) begin
                w = b;
            end else begin
                w = (a.idx <= b.idx) ? a : b;
            end
            select_winner = w;
        end
    endfunction

    integer i;
    always_ff @(posedge clk) begin
        if (rst) begin
            s0_valid <= 1'b0;
            s1_valid <= 1'b0;
            s2_valid <= 1'b0;
            s3_valid <= 1'b0;
            s4_valid <= 1'b0;
            s5_valid <= 1'b0;
            s6_valid <= 1'b0;
        end else if (!stall_in) begin
            s6_valid <= s5_valid;
            s5_valid <= s4_valid;
            s4_valid <= s3_valid;
            s3_valid <= s2_valid;
            s2_valid <= s1_valid;
            s1_valid <= s0_valid;
            s0_valid <= in_fire;

            if (in_fire) begin
                for (i = 0; i < LANES; i = i + 1) begin
                    s0_data[i].val <= $signed(in_values_flat[i*ELEM_BITS +: ELEM_BITS]);
                    s0_data[i].idx <= INDEX_BITS'(i);
                    s0_data[i].tag <= in_tag;
                end
            end

            for (i = 0; i < S1_LANES; i = i + 1) begin
                s1_data[i] <= select_winner(s0_data[2*i], s0_data[2*i+1]);
            end
            for (i = 0; i < S2_LANES; i = i + 1) begin
                s2_data[i] <= select_winner(s1_data[2*i], s1_data[2*i+1]);
            end
            for (i = 0; i < S3_LANES; i = i + 1) begin
                s3_data[i] <= select_winner(s2_data[2*i], s2_data[2*i+1]);
            end
            for (i = 0; i < S4_LANES; i = i + 1) begin
                s4_data[i] <= select_winner(s3_data[2*i], s3_data[2*i+1]);
            end
            for (i = 0; i < S5_LANES; i = i + 1) begin
                s5_data[i] <= select_winner(s4_data[2*i], s4_data[2*i+1]);
            end
            for (i = 0; i < S6_LANES; i = i + 1) begin
                s6_data[i] <= select_winner(s5_data[2*i], s5_data[2*i+1]);
            end
        end
    end

    assign winner_valid = s6_valid;
    assign winner_max   = s6_data[0].val;
    assign winner_index = s6_data[0].idx;
    assign winner_tag   = s6_data[0].tag;

endmodule
