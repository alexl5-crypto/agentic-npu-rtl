module valid_tag_pipeline #(
    parameter int PIPE_LATENCY = 8
) (
    input  logic        clk,
    input  logic        rst,
    input  logic        in_fire,
    input  logic [15:0] in_tag,
    output logic        out_valid,
    output logic [15:0] out_tag
);

    logic [PIPE_LATENCY-1:0] valid_shift;
    logic [15:0]             tag_shift [0:PIPE_LATENCY-1];

    integer i;
    always_ff @(posedge clk) begin
        if (rst) begin
            valid_shift <= '0;
        end else begin
            valid_shift[0] <= in_fire;
            for (i = 1; i < PIPE_LATENCY; i = i + 1) begin
                valid_shift[i] <= valid_shift[i-1];
            end
        end

        // Tag payload shifts every cycle, independent of valid/reset ownership.
        tag_shift[0] <= in_tag;
        for (i = 1; i < PIPE_LATENCY; i = i + 1) begin
            tag_shift[i] <= tag_shift[i-1];
        end
    end

    assign out_valid = valid_shift[PIPE_LATENCY-1];
    assign out_tag   = tag_shift[PIPE_LATENCY-1];

endmodule
