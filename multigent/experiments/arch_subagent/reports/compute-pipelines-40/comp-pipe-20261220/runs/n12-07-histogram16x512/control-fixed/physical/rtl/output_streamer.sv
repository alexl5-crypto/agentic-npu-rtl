module output_streamer #(
    parameter int NUM_BINS = 512,
    parameter int BIN_WIDTH = 9,
    parameter int COUNT_WIDTH = 32,
    parameter int JOB_TAG_WIDTH = 16
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic                    start_dump_pulse,
    input  logic [JOB_TAG_WIDTH-1:0] job_tag_latched,
    output logic [BIN_WIDTH-1:0]   rd_addr,
    input  logic [COUNT_WIDTH-1:0] rd_count,
    output logic                    out_valid,
    input  logic                    out_ready,
    output logic [BIN_WIDTH-1:0]   out_bin,
    output logic [COUNT_WIDTH-1:0] out_count,
    output logic [JOB_TAG_WIDTH-1:0] out_job_tag,
    output logic                    dump_done_pulse,
    output logic                    active
);

    localparam logic [BIN_WIDTH-1:0] LAST_BIN = NUM_BINS - 1;

    logic [BIN_WIDTH-1:0] bin_q;
    logic                 active_q;

    logic                 advance;
    logic                 is_last_bin;
    logic [BIN_WIDTH-1:0] bin_inc;

    assign out_valid    = !rst && active_q;
    assign active       = active_q;

    assign out_bin      = bin_q;
    assign rd_addr      = bin_q;
    assign out_count    = rd_count;
    assign out_job_tag  = job_tag_latched;

    // Shared advance condition for dump traversal (handshake in active dump phase).
    assign advance      = active_q && out_ready;
    assign is_last_bin  = (bin_q == LAST_BIN);
    assign bin_inc      = bin_q + {{(BIN_WIDTH-1){1'b0}}, 1'b1};

    // Pulse when final output transfer is accepted.
    assign dump_done_pulse = active_q && out_ready && !rst && is_last_bin;

    always_ff @(posedge clk) begin
        if (rst) begin
            active_q <= 1'b0;
            bin_q    <= '0;
        end else begin
            if (start_dump_pulse && !active_q) begin
                active_q <= 1'b1;
                bin_q    <= '0;
            end else if (advance) begin
                active_q <= !is_last_bin;
                bin_q    <= is_last_bin ? bin_q : bin_inc;
            end
        end
    end

endmodule
