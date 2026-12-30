// Canonical byte RLE. One FIFO credit is reserved for each input beat, even
// when it produces no pairs. A final beat may produce LANES+1 pairs. Such a
// token retires over two output transfers and retains its credit until both.
// All nonfinal beats generate at most LANES pairs.
module cp_byte_rle #(
    parameter int LANES = 8,
    parameter int TAG_W = 16,
    parameter int MAX_RUN_LENGTH = 255,
    parameter int FIFO_DEPTH = 16,
    localparam int COUNT_W = $clog2(LANES + 1)
) (
    input  logic                 clk,
    input  logic                 rst,
    input  logic                 in_valid,
    output logic                 in_ready,
    input  logic [LANES*8-1:0]   in_data,
    input  logic [COUNT_W-1:0]   in_count,
    input  logic                 in_last,
    input  logic [TAG_W-1:0]     in_tag,
    output logic                 out_valid,
    input  logic                 out_ready,
    output logic [LANES*16-1:0]  out_pairs,
    output logic [COUNT_W-1:0]   out_count,
    output logic                 out_last,
    output logic [TAG_W-1:0]     out_tag
);
    localparam int ENCODED_W = (LANES+1)*16;
    localparam int TOKEN_COUNT_W = $clog2(LANES+2);
    localparam int TOKEN_W = ENCODED_W + TOKEN_COUNT_W + TAG_W + 1;
    localparam logic [8:0] RUN_LIMIT = 9'(MAX_RUN_LENGTH);

    logic input_closed, reserve_ready;
    logic accept;
    assign in_ready = reserve_ready && !input_closed && !rst;
    assign accept = in_valid && in_ready;

    always_ff @(posedge clk) begin
        if (rst)
            input_closed <= 1'b0;
        else if (accept && in_last)
            input_closed <= 1'b1;
        else if (out_valid && out_ready && out_last)
            input_closed <= 1'b0;
    end

    // Register the transition bitmap independently of scanning the spans.
    logic boundary_valid, boundary_last;
    logic [LANES-1:0] boundaries;
    logic [LANES*8-1:0] bytes_q;
    logic [COUNT_W-1:0] count_q;
    logic [TAG_W-1:0] boundary_tag;

    always_ff @(posedge clk) begin
        boundary_valid <= !rst && accept;
        bytes_q <= in_data;
        count_q <= in_count;
        boundary_last <= in_last;
        boundary_tag <= in_tag;
    end

    for (genvar lane = 0; lane < LANES; lane++) begin : g_boundaries
        if (lane == 0) begin : g_first
            assign boundaries[lane] = 1'b1;
        end else begin : g_compare
            always_ff @(posedge clk)
                boundaries[lane] <= COUNT_W'(lane) < in_count &&
                    in_data[lane*8 +: 8] != in_data[(lane-1)*8 +: 8];
        end
    end

    // Introduce one pair candidate per lane. Only the last byte of a
    // within-beat run marks a pair to keep.
    logic spans_valid, spans_last;
    logic [LANES*16-1:0] pairs;
    logic [LANES-1:0] ends;
    logic [TAG_W-1:0] spans_tag;

    always_ff @(posedge clk) begin
        spans_valid <= !rst && boundary_valid;
        spans_last <= boundary_last;
        spans_tag <= boundary_tag;
    end

    for (genvar lane = 0; lane < LANES; lane++) begin : g_spans
        logic [7:0] span_len;
        logic next_boundary;

        if (lane == LANES-1) begin : g_tail
            assign next_boundary = 1'b0;
        end else begin : g_next
            assign next_boundary = boundaries[lane+1];
        end

        always_comb begin
            span_len = 8'(lane+1);
            for (int earlier = 1; earlier <= lane; earlier++)
                if (boundaries[earlier])
                    span_len = 8'(lane+1-earlier);
        end

        always_ff @(posedge clk) begin
            pairs[lane*16 +: 16] <= {bytes_q[lane*8 +: 8], span_len};
            ends[lane] <= COUNT_W'(lane) < count_q &&
                          (count_q == COUNT_W'(lane+1) || next_boundary);
        end
    end

    // The inner queue drains every cycle. Its depth exceeds the fixed
    // compaction latency, so the transition/span pipeline always has capacity.
    logic runs_valid, runs_last;
    /* verilator lint_off UNUSEDSIGNAL */
    logic runs_ready;
    /* verilator lint_on UNUSEDSIGNAL */
    logic [LANES*16-1:0] runs;
    logic [COUNT_W-1:0] run_count;
    logic [TAG_W-1:0] runs_tag;

    cp_compact_tree #(.LANES(LANES), .LANE_W(16), .TAG_W(TAG_W+1)) local_runs (
        .clk, .rst,
        .in_valid(spans_valid), .in_ready(runs_ready),
        .in_data(pairs), .in_keep(ends), .in_tag({spans_last, spans_tag}),
        .out_valid(runs_valid), .out_ready(1'b1), .out_data(runs),
        .out_count(run_count), .out_tag({runs_last, runs_tag})
    );

    // Only the first local run can join the previous beat's trailing run.
    // Register the release candidates before formatting the output token.
    logic carry_valid;
    logic [7:0] carry_value, carry_len;
    logic matching, overflow;
    logic [8:0] combined, remainder;
    logic [15:0] last_run;
    logic formed_valid, formed_last, leading_valid, merged_valid;
    logic [15:0] leading_pair, merged_pair;
    logic [COUNT_W-1:0] later_count;
    logic [LANES*16-1:0] later_pairs;
    logic [TAG_W-1:0] formed_tag;

    assign matching = carry_valid && carry_value == runs[15:8];
    assign combined = {1'b0, runs[7:0]} + (matching ? {1'b0, carry_len} : 9'b0);
    assign overflow = combined > RUN_LIMIT;
    assign remainder = overflow ? combined - RUN_LIMIT : combined;
    assign last_run = runs[(run_count-1'b1)*16 +: 16];

    always_ff @(posedge clk) begin
        if (rst)
            carry_valid <= 1'b0;
        else if (runs_valid)
            carry_valid <= !runs_last;

        if (runs_valid) begin
            carry_value <= (run_count > COUNT_W'(1)) ? last_run[15:8] : runs[15:8];
            carry_len <= (run_count > COUNT_W'(1)) ? last_run[7:0] : remainder[7:0];
        end

        formed_valid <= !rst && runs_valid;
        formed_last <= runs_last;
        formed_tag <= runs_tag;
        leading_valid <= (carry_valid && !matching) || overflow;
        leading_pair <= overflow ? {runs[15:8], RUN_LIMIT[7:0]} : {carry_value, carry_len};
        merged_valid <= (run_count > COUNT_W'(1)) || runs_last;
        merged_pair <= {runs[15:8], remainder[7:0]};
        later_count <= runs_last ? run_count-1'b1 :
                       (run_count > COUNT_W'(1)) ? run_count-COUNT_W'(2) : '0;
        for (int i = 0; i < LANES-1; i++) begin
            later_pairs[i*16 +: 16] <=
                (COUNT_W'(i+1) < run_count &&
                 (runs_last || COUNT_W'(i+2) < run_count)) ? runs[(i+1)*16 +: 16] : '0;
        end
        later_pairs[(LANES-1)*16 +: 16] <= '0;
    end

    logic packed_valid, packed_last;
    logic [LANES*16-1:0] base_pairs;
    logic [ENCODED_W-1:0] packed_pairs;
    logic [TOKEN_COUNT_W-1:0] packed_count;
    logic [TAG_W-1:0] packed_tag;

    // The later runs follow the first run, and there can be only one
    // additional leading pair. Positioning needs a single fixed shift.
    generate
        if (LANES > 1) begin : g_base_multiple
            assign base_pairs = {later_pairs[(LANES-1)*16-1:0], merged_valid ? merged_pair : 16'b0};
        end else begin : g_base_single
            assign base_pairs = merged_valid ? merged_pair : 16'b0;
        end
    endgenerate

    always_ff @(posedge clk) begin
        packed_valid <= !rst && formed_valid;
        packed_pairs <= leading_valid ? {base_pairs, leading_pair} : {16'b0, base_pairs};
        packed_count <= TOKEN_COUNT_W'(later_count) + TOKEN_COUNT_W'(merged_valid)
                       + TOKEN_COUNT_W'(leading_valid);
        packed_last <= formed_last;
        packed_tag <= formed_tag;
    end

    logic queue_valid, queue_ready, queue_last, split_held;
    logic [ENCODED_W-1:0] queue_pairs;
    logic [TOKEN_COUNT_W-1:0] queue_count;
    logic [TAG_W-1:0] queue_tag;
    logic needs_split;

    assign needs_split = queue_count > TOKEN_COUNT_W'(LANES);
    assign out_valid = queue_valid && queue_count != 0;
    assign out_last = out_valid && queue_last && (!needs_split || split_held);
    assign out_count = split_held ? COUNT_W'(1) : needs_split ? COUNT_W'(LANES) : COUNT_W'(queue_count);
    assign out_pairs = split_held ? {{((LANES-1)*16){1'b0}}, queue_pairs[LANES*16 +: 16]}
                                  : queue_pairs[LANES*16-1:0];
    assign out_tag = queue_tag;
    assign queue_ready = (queue_count == 0) || (out_ready && (!needs_split || split_held));

    always_ff @(posedge clk) begin
        if (rst)
            split_held <= 1'b0;
        else if (out_valid && out_ready)
            split_held <= needs_split && !split_held;
    end

    cp_credit_sink #(.DATA_W(TOKEN_W), .DEPTH(FIFO_DEPTH)) result_queue (
        .clk, .rst, .reserve_valid(in_valid && !input_closed && !rst), .reserve_ready,
        .result_valid(packed_valid), .result_data({packed_tag, packed_last, packed_count, packed_pairs}),
        .out_valid(queue_valid), .out_ready(queue_ready),
        .out_data({queue_tag, queue_last, queue_count, queue_pairs})
    );

    if (LANES < 1 || LANES > 8 || MAX_RUN_LENGTH < LANES || MAX_RUN_LENGTH > 255) begin : g_bad_parameters
        initial $fatal(1, "cp_byte_rle requires 1..8 lanes and LANES <= MAX_RUN_LENGTH <= 255");
    end
endmodule
