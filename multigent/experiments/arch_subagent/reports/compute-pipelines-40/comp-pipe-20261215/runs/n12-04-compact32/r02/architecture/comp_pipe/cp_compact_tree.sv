// Stable lane-order compaction. Each accepted beat reserves one output slot.
// Padded lanes are permanently invalid and disappear at the public output.
// Each binary merge uses one registered, constant-distance shift per count bit.
module cp_compact_tree #(
    parameter int LANES = 32,
    parameter int LANE_W = 32,
    parameter int TAG_W = 16,
    parameter int COUNT_W = $clog2(LANES + 1),
    parameter int FIFO_DEPTH = 32
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    in_valid,
    output logic                    in_ready,
    input  logic [LANES*LANE_W-1:0] in_data,
    input  logic [LANES-1:0]        in_keep,
    input  logic [TAG_W-1:0]        in_tag,
    output logic                    out_valid,
    input  logic                    out_ready,
    output logic [LANES*LANE_W-1:0] out_data,
    output logic [COUNT_W-1:0]      out_count,
    output logic [TAG_W-1:0]        out_tag
);
    localparam int LEVELS = $clog2(LANES);
    localparam int PADDED_LANES = 1 << LEVELS;
    localparam int PIPE_STAGES = 1 + LEVELS * (LEVELS + 1) / 2;
    localparam int WORD_W = LANES*LANE_W + COUNT_W + TAG_W;

    logic [PADDED_LANES*LANE_W-1:0] values [0:LEVELS];
    logic [COUNT_W-1:0] counts [0:LEVELS][0:PADDED_LANES-1];
    logic [PIPE_STAGES-1:0] valid_pipe;
    logic [TAG_W-1:0] tag_pipe [0:PIPE_STAGES-1];
    logic reserve_ready;

    assign in_ready = reserve_ready && !rst;

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_pipe <= '0;
        end else begin
            valid_pipe[0] <= in_valid && in_ready;
            for (int i = 1; i < PIPE_STAGES; i++)
                valid_pipe[i] <= valid_pipe[i-1];
        end
        tag_pipe[0] <= in_tag;
        for (int i = 1; i < PIPE_STAGES; i++)
            tag_pipe[i] <= tag_pipe[i-1];
    end

    for (genvar lane = 0; lane < PADDED_LANES; lane++) begin : g_leaf
        if (lane < LANES) begin : g_real
            always_ff @(posedge clk) begin
                counts[0][lane] <= COUNT_W'(in_keep[lane]);
                values[0][lane*LANE_W +: LANE_W] <= in_keep[lane] ?
                    in_data[lane*LANE_W +: LANE_W] : '0;
            end
        end else begin : g_padding
            assign counts[0][lane] = '0;
            assign values[0][lane*LANE_W +: LANE_W] = '0;
        end
    end

    for (genvar level = 1; level <= LEVELS; level++) begin : g_level
        localparam int HALF_W = LANE_W * (1 << (level-1));
        localparam int GROUP_W = 2 * HALF_W;

        for (genvar group = 0; group < (PADDED_LANES >> level); group++) begin : g_group
            logic [GROUP_W-1:0] shifted_right [0:level-1];
            logic [HALF_W-1:0] left [0:level-1];
            logic [COUNT_W-1:0] total [0:level-1];

            for (genvar k = 0; k < level; k++) begin : g_shift
                localparam int DISTANCE = LANE_W * (1 << k);
                logic [GROUP_W-1:0] right_in;
                logic [level-1:0] left_count_in;
                logic [level-1:0] left_count_pipe;
                logic [GROUP_W-1:0] right_next;

                if (k == 0) begin : g_input
                    assign right_in = {{HALF_W{1'b0}},
                        values[level-1][group*GROUP_W + HALF_W +: HALF_W]};
                    assign left_count_in = level'(counts[level-1][2*group]);
                    always_ff @(posedge clk) begin
                        left[k] <= values[level-1][group*GROUP_W +: HALF_W];
                        total[k] <= counts[level-1][2*group] + counts[level-1][2*group+1];
                    end
                end else begin : g_previous
                    assign right_in = shifted_right[k-1];
                    assign left_count_in = g_shift[k-1].left_count_pipe;
                    always_ff @(posedge clk) begin
                        left[k] <= left[k-1];
                        total[k] <= total[k-1];
                    end
                end

                assign right_next = left_count_in[k] ? right_in << DISTANCE : right_in;

                if (k == level-1) begin : g_output
                    // The two contributions are disjoint because the left's unused
                    // lanes are already zero and the right is shifted by left count.
                    wire [HALF_W-1:0] left_final;
                    if (k == 0) begin : g_first
                        assign left_final = values[level-1][group*GROUP_W +: HALF_W];
                    end else begin : g_held
                        assign left_final = left[k-1];
                    end
                    always_ff @(posedge clk)
                        shifted_right[k] <= right_next | {{HALF_W{1'b0}}, left_final};
                end else begin : g_intermediate
                    always_ff @(posedge clk)
                        shifted_right[k] <= right_next;
                end

                always_ff @(posedge clk)
                    left_count_pipe <= left_count_in;
            end

            assign values[level][group*GROUP_W +: GROUP_W] = shifted_right[level-1];
            assign counts[level][group] = total[level-1];
        end
    end

    cp_credit_sink #(.DATA_W(WORD_W), .DEPTH(FIFO_DEPTH)) output_queue (
        .clk, .rst,
        .reserve_valid(in_valid && !rst),
        .reserve_ready,
        .result_valid(valid_pipe[PIPE_STAGES-1]),
        .result_data({tag_pipe[PIPE_STAGES-1], counts[LEVELS][0],
                      values[LEVELS][LANES*LANE_W-1:0]}),
        .out_valid, .out_ready,
        .out_data({out_tag, out_count, out_data})
    );
endmodule
