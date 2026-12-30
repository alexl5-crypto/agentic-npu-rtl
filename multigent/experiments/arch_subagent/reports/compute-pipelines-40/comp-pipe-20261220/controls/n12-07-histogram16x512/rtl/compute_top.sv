module compute_top #(
    parameter int LANES = 16,
    parameter int NUM_BINS = 512,
    parameter int MAX_BEATS = 4096,
    parameter int BIN_WIDTH = 9,
    parameter int COUNT_WIDTH = 32,
    parameter int JOB_TAG_WIDTH = 16
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         start_valid,
    output logic                         start_ready,
    input  logic [JOB_TAG_WIDTH-1:0]     job_tag,
    output logic                         busy,
    input  logic                         in_valid,
    output logic                         in_ready,
    input  logic [LANES*BIN_WIDTH-1:0]   in_bins,
    input  logic [LANES-1:0]             in_keep,
    input  logic                         in_last,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic [BIN_WIDTH-1:0]         out_bin,
    output logic [COUNT_WIDTH-1:0]       out_count,
    output logic [JOB_TAG_WIDTH-1:0]     out_job_tag
);

    localparam int BEAT_CNT_W = (MAX_BEATS <= 1) ? 1 : $clog2(MAX_BEATS + 1);

    typedef enum logic [1:0] {
        S_IDLE       = 2'd0,
        S_ACCUMULATE = 2'd1,
        S_OUTPUT     = 2'd2
    } state_t;

    state_t                    state_q, state_d;
    logic [BEAT_CNT_W-1:0]     beat_count_q, beat_count_d;
    logic [JOB_TAG_WIDTH-1:0]  job_tag_q, job_tag_d;

    logic start_fire;
    logic in_fire;
    logic abort_overrun;
    logic end_of_input;

    logic clear_pulse;
    logic update_fire;

    logic [BIN_WIDTH-1:0]      hist_rd_addr;
    logic [COUNT_WIDTH-1:0]    hist_rd_count;

    logic start_dump_pulse;
    logic dump_done_pulse;
    logic dump_active;

    // Handshake outputs by phase
    always_comb begin
        start_ready = 1'b0;
        in_ready    = 1'b0;

        if (!rst) begin
            case (state_q)
                S_IDLE:       start_ready = 1'b1;
                S_ACCUMULATE: in_ready    = 1'b1;
                default: begin end
            endcase
        end
    end

    assign start_fire = start_valid && start_ready && !rst;
    assign in_fire    = in_valid && in_ready && !rst;

    assign abort_overrun = in_fire && (beat_count_q == MAX_BEATS) && !in_last;
    assign end_of_input  = in_fire && in_last && !abort_overrun;

    assign clear_pulse    = start_fire;
    assign update_fire    = in_fire && !abort_overrun;
    assign start_dump_pulse = (state_q == S_ACCUMULATE) && end_of_input;

    // Busy from active states
    always_comb begin
        busy = (!rst) && (state_q != S_IDLE);
    end

    // Next-state logic
    always_comb begin
        state_d      = state_q;
        beat_count_d = beat_count_q;
        job_tag_d    = job_tag_q;

        case (state_q)
            S_IDLE: begin
                beat_count_d = '0;
                if (start_fire) begin
                    job_tag_d = job_tag;
                    state_d   = S_ACCUMULATE;
                end
            end

            S_ACCUMULATE: begin
                if (abort_overrun) begin
                    state_d      = S_IDLE;
                    beat_count_d = '0;
                end else if (in_fire) begin
                    beat_count_d = beat_count_q + {{(BEAT_CNT_W-1){1'b0}}, 1'b1};
                    if (in_last) begin
                        state_d = S_OUTPUT;
                    end
                end
            end

            S_OUTPUT: begin
                if (dump_done_pulse) begin
                    state_d      = S_IDLE;
                    beat_count_d = '0;
                end
            end

            default: begin
                state_d      = S_IDLE;
                beat_count_d = '0;
            end
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state_q      <= S_IDLE;
            beat_count_q <= '0;
            job_tag_q    <= '0;
        end else begin
            state_q      <= state_d;
            beat_count_q <= beat_count_d;
            job_tag_q    <= job_tag_d;
        end
    end

    histogram_core #(
        .LANES(LANES),
        .NUM_BINS(NUM_BINS),
        .BIN_WIDTH(BIN_WIDTH),
        .COUNT_WIDTH(COUNT_WIDTH)
    ) u_histogram_core (
        .clk        (clk),
        .rst        (rst),
        .clear_pulse(clear_pulse),
        .update_fire(update_fire),
        .update_bins(in_bins),
        .update_keep(in_keep),
        .rd_addr    (hist_rd_addr),
        .rd_count   (hist_rd_count)
    );

    output_streamer #(
        .NUM_BINS(NUM_BINS),
        .BIN_WIDTH(BIN_WIDTH),
        .COUNT_WIDTH(COUNT_WIDTH),
        .JOB_TAG_WIDTH(JOB_TAG_WIDTH)
    ) u_output_streamer (
        .clk            (clk),
        .rst            (rst),
        .start_dump_pulse(start_dump_pulse),
        .job_tag_latched(job_tag_q),
        .rd_addr        (hist_rd_addr),
        .rd_count       (hist_rd_count),
        .out_valid      (out_valid),
        .out_ready      (out_ready),
        .out_bin        (out_bin),
        .out_count      (out_count),
        .out_job_tag    (out_job_tag),
        .dump_done_pulse(dump_done_pulse),
        .active         (dump_active)
    );

endmodule
