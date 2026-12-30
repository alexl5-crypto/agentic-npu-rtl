module packet_crc_core #(
    parameter int unsigned BEAT_WIDTH_BITS  = 512,
    parameter int unsigned CRC_WIDTH_BITS   = 32,
    parameter int unsigned TAG_WIDTH_BITS   = 16,
    parameter int unsigned MAX_PACKET_BEATS = 16
) (
    input  logic                       clk,
    input  logic                       rst,
    input  logic                       in_valid,
    output logic                       in_ready,
    input  logic [BEAT_WIDTH_BITS-1:0] in_data,
    input  logic                       in_last,
    input  logic [TAG_WIDTH_BITS-1:0]  in_tag,
    output logic                       out_valid,
    input  logic                       out_ready,
    output logic [CRC_WIDTH_BITS-1:0]  out_crc,
    output logic [TAG_WIDTH_BITS-1:0]  out_tag,
    output logic [CRC_WIDTH_BITS-1:0]  crc_curr,
    output logic [BEAT_WIDTH_BITS-1:0] crc_data_beat,
    input  logic [CRC_WIDTH_BITS-1:0]  crc_next
);

    typedef enum logic [1:0] {
        ST_IDLE           = 2'b00,
        ST_ACCUMULATE     = 2'b01,
        ST_RESULT_PENDING = 2'b10,
        ST_ERROR_HALT     = 2'b11
    } state_t;

    localparam logic [CRC_WIDTH_BITS-1:0] CRC_INIT = {CRC_WIDTH_BITS{1'b1}};
    localparam logic [4:0] MAX_PACKET_BEATS_U5 = 5'(MAX_PACKET_BEATS);

    state_t                    state_q;
    logic [CRC_WIDTH_BITS-1:0] crc_state_q;
    logic [TAG_WIDTH_BITS-1:0] tag_latch_q;
    logic                      tag_valid_q;
    logic [4:0]                beat_count_q;

    logic                      result_valid_q;
    logic [CRC_WIDTH_BITS-1:0] result_crc_q;
    logic [TAG_WIDTH_BITS-1:0] result_tag_q;

    logic                      accepted_in;
    logic                      accepted_out;
    logic [4:0]                prospective_count;
    logic                      violation_tag_mismatch;
    logic                      violation_missing_last;
    logic                      violation_any;

    logic                      result_enqueue;
    logic                      result_clear;
    logic [CRC_WIDTH_BITS-1:0] result_crc_d;
    logic [TAG_WIDTH_BITS-1:0] result_tag_d;

    logic                      result_crc_we_root;
    logic                      result_crc_we_lo;
    logic                      result_crc_we_hi;
    logic                      result_crc_we_b0;
    logic                      result_crc_we_b1;
    logic                      result_crc_we_b2;
    logic                      result_crc_we_b3;

    assign out_valid = (!rst) && (state_q == ST_RESULT_PENDING) && result_valid_q;
    assign out_crc   = result_crc_q;
    assign out_tag   = result_tag_q;

    always_comb begin
        if (rst) begin
            in_ready = 1'b0;
        end else begin
            unique case (state_q)
                ST_IDLE:           in_ready = 1'b1;
                ST_ACCUMULATE:     in_ready = 1'b1;
                ST_RESULT_PENDING: in_ready = out_ready;
                default:           in_ready = 1'b0;
            endcase
        end
    end

    assign accepted_in  = in_valid && in_ready && !rst;
    assign accepted_out = out_valid && out_ready && !rst;

    assign crc_data_beat = in_data;
    assign crc_curr = (state_q == ST_ACCUMULATE) ? crc_state_q : CRC_INIT;

    always_comb begin
        if (state_q == ST_ACCUMULATE) begin
            prospective_count = beat_count_q + 5'd1;
        end else begin
            prospective_count = 5'd1;
        end
    end

    assign violation_tag_mismatch = accepted_in && (state_q == ST_ACCUMULATE) && (in_tag != tag_latch_q);
    assign violation_missing_last = accepted_in && (!in_last) && (prospective_count >= MAX_PACKET_BEATS_U5);
    assign violation_any = violation_tag_mismatch || violation_missing_last;

    assign result_enqueue = accepted_in && in_last && !violation_any;
    assign result_clear   = accepted_out || (accepted_in && violation_any);

    assign result_crc_d = ~crc_next;
    assign result_tag_d = (state_q == ST_ACCUMULATE) ? tag_latch_q : in_tag;

    always_comb begin
        result_crc_we_root = result_enqueue;
        result_crc_we_lo   = result_crc_we_root;
        result_crc_we_hi   = result_crc_we_root;
        result_crc_we_b0   = result_crc_we_lo;
        result_crc_we_b1   = result_crc_we_lo;
        result_crc_we_b2   = result_crc_we_hi;
        result_crc_we_b3   = result_crc_we_hi;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state_q      <= ST_IDLE;
            crc_state_q  <= '0;
            tag_latch_q  <= '0;
            tag_valid_q  <= 1'b0;
            beat_count_q <= 5'd0;
        end else begin
            unique case (state_q)
                ST_IDLE: begin
                    if (accepted_in) begin
                        if (violation_any) begin
                            state_q      <= ST_ERROR_HALT;
                            beat_count_q <= 5'd0;
                            tag_valid_q  <= 1'b0;
                        end else begin
                            crc_state_q  <= crc_next;
                            tag_latch_q  <= in_tag;
                            tag_valid_q  <= 1'b1;
                            beat_count_q <= 5'd1;

                            if (in_last) begin
                                state_q      <= ST_RESULT_PENDING;
                                beat_count_q <= 5'd0;
                                tag_valid_q  <= 1'b0;
                            end else begin
                                state_q <= ST_ACCUMULATE;
                            end
                        end
                    end
                end

                ST_ACCUMULATE: begin
                    if (accepted_in) begin
                        if (violation_any) begin
                            state_q      <= ST_ERROR_HALT;
                            beat_count_q <= 5'd0;
                            tag_valid_q  <= 1'b0;
                        end else begin
                            crc_state_q <= crc_next;
                            if (in_last) begin
                                state_q      <= ST_RESULT_PENDING;
                                beat_count_q <= 5'd0;
                                tag_valid_q  <= 1'b0;
                            end else begin
                                beat_count_q <= prospective_count;
                            end
                        end
                    end
                end

                ST_RESULT_PENDING: begin
                    if (accepted_out) begin
                        if (accepted_in) begin
                            if (violation_any) begin
                                state_q      <= ST_ERROR_HALT;
                                beat_count_q <= 5'd0;
                                tag_valid_q  <= 1'b0;
                            end else begin
                                crc_state_q  <= crc_next;
                                tag_latch_q  <= in_tag;
                                tag_valid_q  <= 1'b1;
                                beat_count_q <= 5'd1;

                                if (in_last) begin
                                    state_q      <= ST_RESULT_PENDING;
                                    beat_count_q <= 5'd0;
                                    tag_valid_q  <= 1'b0;
                                end else begin
                                    state_q <= ST_ACCUMULATE;
                                end
                            end
                        end else begin
                            state_q      <= ST_IDLE;
                            beat_count_q <= 5'd0;
                            tag_valid_q  <= 1'b0;
                        end
                    end
                end

                default: begin
                    state_q <= ST_ERROR_HALT;
                end
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            result_valid_q <= 1'b0;
            result_tag_q   <= '0;
            result_crc_q   <= '0;
        end else begin
            if (result_clear) begin
                result_valid_q <= 1'b0;
            end

            if (result_enqueue) begin
                result_valid_q <= 1'b1;
                result_tag_q   <= result_tag_d;
            end

            if (result_crc_we_b0) result_crc_q[7:0]   <= result_crc_d[7:0];
            if (result_crc_we_b1) result_crc_q[15:8]  <= result_crc_d[15:8];
            if (result_crc_we_b2) result_crc_q[23:16] <= result_crc_d[23:16];
            if (result_crc_we_b3) result_crc_q[31:24] <= result_crc_d[31:24];
        end
    end

endmodule
