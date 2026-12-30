module crc512_update_comb #(
    parameter int unsigned BEAT_WIDTH_BITS = 512,
    parameter int unsigned CRC_WIDTH_BITS  = 32
) (
    input  logic [CRC_WIDTH_BITS-1:0]  crc_in,
    input  logic [BEAT_WIDTH_BITS-1:0] data_in,
    output logic [CRC_WIDTH_BITS-1:0]  crc_out
);

    localparam logic [CRC_WIDTH_BITS-1:0] CRC32_POLY = 32'hedb88320;
    logic [CRC_WIDTH_BITS-1:0] c_work;

    always_comb begin
        c_work = crc_in;
        for (int i = 0; i < BEAT_WIDTH_BITS; i++) begin
            if (c_work[0] ^ data_in[i]) begin
                c_work = {1'b0, c_work[CRC_WIDTH_BITS-1:1]} ^ CRC32_POLY;
            end else begin
                c_work = {1'b0, c_work[CRC_WIDTH_BITS-1:1]};
            end
        end
        crc_out = c_work;
    end

endmodule
