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

    cp_p4_hist_pipeline #(.MAX_BEATS(MAX_BEATS),.TAG_W(JOB_TAG_WIDTH)) histogram(.*);
endmodule
