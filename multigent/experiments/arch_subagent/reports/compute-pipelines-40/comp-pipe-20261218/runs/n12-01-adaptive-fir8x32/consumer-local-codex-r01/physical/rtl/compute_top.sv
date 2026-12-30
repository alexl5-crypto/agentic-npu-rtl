module compute_top #(
    parameter int CHANNELS         = 8,
    parameter int TAPS             = 32,
    parameter int SAMPLE_WIDTH     = 16,
    parameter int COEFF_WIDTH      = 16,
    parameter int PRODUCT_WIDTH    = 32,
    parameter int ACC_WIDTH        = 48,
    parameter int TAG_WIDTH        = 16,
    parameter int PIPELINE_LATENCY = 8
) (
    input  logic                             clk,
    input  logic                             rst,
    input  logic                             in_valid,
    output logic                             in_ready,
    input  logic [CHANNELS*SAMPLE_WIDTH-1:0] in_samples,
    input  logic [TAPS*COEFF_WIDTH-1:0]      in_coeffs,
    input  logic [TAG_WIDTH-1:0]             in_tag,
    output logic                             out_valid,
    input  logic                             out_ready,
    output logic [CHANNELS*ACC_WIDTH-1:0]    out_samples,
    output logic [TAG_WIDTH-1:0]             out_tag
);

    cp_p3_fir_bank #(.CHANNELS(CHANNELS),.TAPS(TAPS),.W(SAMPLE_WIDTH),
        .TAG(TAG_WIDTH),.ACC(ACC_WIDTH)) bank(.*);

endmodule
