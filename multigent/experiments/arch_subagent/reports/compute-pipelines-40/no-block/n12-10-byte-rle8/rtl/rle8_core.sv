module rle8_core #(
    parameter int MAX_PACKET_BYTES           = 1024,
    parameter int MAX_INPUT_BYTES_PER_BEAT  = 8,
    parameter int MAX_OUTPUT_PAIRS_PER_BEAT = 8,
    parameter int MAX_RUN_LENGTH             = 255,
    parameter int TAG_WIDTH                  = 16,
    parameter int OUTPUT_FIFO_BEATS          = 16
) (
    input  logic                 clk,
    input  logic                 rst,
    input  logic                 in_valid,
    output logic                 in_ready,
    input  logic [63:0]          in_data,
    input  logic [3:0]           in_count,
    input  logic                 in_last,
    input  logic [15:0]          in_tag,
    output logic                 out_valid,
    input  logic                 out_ready,
    output logic [127:0]         out_pairs,
    output logic [3:0]           out_count,
    output logic                 out_last,
    output logic [15:0]          out_tag
);

    localparam int PACKET_CNT_W = (MAX_PACKET_BYTES <= 1) ? 1 : $clog2(MAX_PACKET_BYTES + 1);
    localparam int FIFO_PTR_W   = (OUTPUT_FIFO_BEATS <= 2) ? 1 : $clog2(OUTPUT_FIFO_BEATS);
    localparam int FIFO_LVL_W   = $clog2(OUTPUT_FIFO_BEATS + 1);

    typedef enum logic [1:0] {
        ST_IDLE       = 2'd0,
        ST_ACTIVE     = 2'd1,
        ST_ERROR_DRAIN= 2'd2
    } state_t;

    function automatic logic [FIFO_PTR_W-1:0] ptr_inc(input logic [FIFO_PTR_W-1:0] p);
        if (p == OUTPUT_FIFO_BEATS-1) ptr_inc = '0;
        else                          ptr_inc = p + 1'b1;
    endfunction

    state_t state_q, state_d;

    logic run_valid_q, run_valid_d;
    logic [7:0] run_value_q, run_value_d;
    logic [7:0] run_len_q, run_len_d;

    logic [TAG_WIDTH-1:0] pkt_tag_q, pkt_tag_d;
    logic [PACKET_CNT_W-1:0] byte_count_q, byte_count_d;
    logic packet_input_done_q, packet_input_done_d;

    logic [127:0] packer_pairs_q, packer_pairs_d;
    logic [3:0]   packer_count_q, packer_count_d;
    logic [TAG_WIDTH-1:0] packer_tag_q, packer_tag_d;
    logic packer_last_q, packer_last_d;

    logic err_wait_last_q, err_wait_last_d;

    logic [127:0] fifo_pairs_mem [0:OUTPUT_FIFO_BEATS-1];
    logic [3:0]   fifo_count_mem [0:OUTPUT_FIFO_BEATS-1];
    logic         fifo_last_mem  [0:OUTPUT_FIFO_BEATS-1];
    logic [TAG_WIDTH-1:0] fifo_tag_mem [0:OUTPUT_FIFO_BEATS-1];

    logic [FIFO_PTR_W-1:0] rd_ptr_q, rd_ptr_d;
    logic [FIFO_PTR_W-1:0] wr_ptr_q, wr_ptr_d;
    logic [FIFO_LVL_W-1:0] fifo_level_q, fifo_level_d;

    logic pop_fifo, push_fifo;
    logic fifo_can_push;

    logic [127:0] push_pairs;
    logic [3:0]   push_count;
    logic         push_last;
    logic [TAG_WIDTH-1:0] push_tag;

    logic [127:0] fifo_head_pairs;
    logic [3:0]   fifo_head_count;
    logic         fifo_head_last;
    logic [TAG_WIDTH-1:0] fifo_head_tag;

    logic count_legal;
    logic tag_mismatch;
    logic overflow_bytes;
    logic illegal_if_accept;

    logic in_xfer;

    assign fifo_head_pairs = fifo_pairs_mem[rd_ptr_q];
    assign fifo_head_count = fifo_count_mem[rd_ptr_q];
    assign fifo_head_last  = fifo_last_mem[rd_ptr_q];
    assign fifo_head_tag   = fifo_tag_mem[rd_ptr_q];

    assign out_valid = (!rst) && (fifo_level_q != 0);
    assign out_pairs = out_valid ? fifo_head_pairs : 128'd0;
    assign out_count = out_valid ? fifo_head_count : 4'd0;
    assign out_last  = out_valid ? fifo_head_last  : 1'b0;
    assign out_tag   = out_valid ? fifo_head_tag   : '0;

    always_comb begin
        integer i;
        integer lane;
        integer in_count_int;
        integer rem_count;

        logic [15:0] emit_pairs [0:8];
        logic [3:0]  emit_count;

        logic sim_run_valid;
        logic [7:0] sim_run_value;
        logic [7:0] sim_run_len;

        logic [15:0] work_pairs [0:16];
        logic [4:0]  work_count;

        logic need_push_from_input;
        logic input_feasible;

        logic [TAG_WIDTH-1:0] cur_tag;

        state_d             = state_q;
        run_valid_d         = run_valid_q;
        run_value_d         = run_value_q;
        run_len_d           = run_len_q;
        pkt_tag_d           = pkt_tag_q;
        byte_count_d        = byte_count_q;
        packet_input_done_d = packet_input_done_q;
        packer_pairs_d      = packer_pairs_q;
        packer_count_d      = packer_count_q;
        packer_tag_d        = packer_tag_q;
        packer_last_d       = packer_last_q;
        err_wait_last_d     = err_wait_last_q;

        rd_ptr_d            = rd_ptr_q;
        wr_ptr_d            = wr_ptr_q;
        fifo_level_d        = fifo_level_q;

        push_fifo           = 1'b0;
        push_pairs          = 128'd0;
        push_count          = 4'd0;
        push_last           = 1'b0;
        push_tag            = '0;

        pop_fifo            = (!rst) && (fifo_level_q != 0) && out_ready;
        fifo_can_push       = (fifo_level_q < OUTPUT_FIFO_BEATS) || pop_fifo;

        in_count_int        = in_count;
        count_legal         = (in_count >= 4'd1) && (in_count <= MAX_INPUT_BYTES_PER_BEAT);
        tag_mismatch        = (state_q == ST_ACTIVE) && (in_tag[TAG_WIDTH-1:0] != pkt_tag_q);
        overflow_bytes      = ((byte_count_q + in_count) > MAX_PACKET_BYTES);
        illegal_if_accept   = (!count_legal) || ((state_q == ST_ACTIVE) && tag_mismatch) || overflow_bytes;

        emit_count          = 4'd0;
        sim_run_valid       = (state_q == ST_ACTIVE) ? run_valid_q : 1'b0;
        sim_run_value       = (state_q == ST_ACTIVE) ? run_value_q : 8'd0;
        sim_run_len         = (state_q == ST_ACTIVE) ? run_len_q   : 8'd0;
        cur_tag             = (state_q == ST_IDLE) ? in_tag[TAG_WIDTH-1:0] : pkt_tag_q;

        for (i = 0; i <= 8; i = i + 1) begin
            emit_pairs[i] = 16'd0;
        end

        if (!illegal_if_accept) begin
            for (lane = 0; lane < 8; lane = lane + 1) begin
                if (lane < in_count_int) begin
                    logic [7:0] b;
                    b = in_data[8*lane +: 8];

                    if (!sim_run_valid) begin
                        sim_run_valid = 1'b1;
                        sim_run_value = b;
                        sim_run_len   = 8'd1;
                    end else if (b == sim_run_value) begin
                        if (sim_run_len == MAX_RUN_LENGTH[7:0]) begin
                            emit_pairs[emit_count] = {sim_run_value, MAX_RUN_LENGTH[7:0]};
                            emit_count = emit_count + 1'b1;
                            sim_run_valid = 1'b1;
                            sim_run_value = b;
                            sim_run_len   = 8'd1;
                        end else begin
                            sim_run_len = sim_run_len + 1'b1;
                        end
                    end else begin
                        emit_pairs[emit_count] = {sim_run_value, sim_run_len};
                        emit_count = emit_count + 1'b1;
                        sim_run_valid = 1'b1;
                        sim_run_value = b;
                        sim_run_len   = 8'd1;
                    end
                end
            end

            if (in_last && sim_run_valid) begin
                emit_pairs[emit_count] = {sim_run_value, sim_run_len};
                emit_count = emit_count + 1'b1;
                sim_run_valid = 1'b0;
                sim_run_len   = 8'd0;
            end
        end

        for (i = 0; i <= 16; i = i + 1) begin
            work_pairs[i] = 16'd0;
        end

        for (i = 0; i < 8; i = i + 1) begin
            if (i < packer_count_q)
                work_pairs[i] = packer_pairs_q[16*i +: 16];
        end

        for (i = 0; i < emit_count; i = i + 1) begin
            work_pairs[packer_count_q + i] = emit_pairs[i];
        end

        work_count = packer_count_q + emit_count;

        need_push_from_input = (work_count >= MAX_OUTPUT_PAIRS_PER_BEAT) || (in_last && (work_count != 0));
        if (need_push_from_input)
            rem_count = work_count - MAX_OUTPUT_PAIRS_PER_BEAT;
        else
            rem_count = work_count;

        input_feasible = ((!need_push_from_input) || fifo_can_push) && (rem_count <= MAX_OUTPUT_PAIRS_PER_BEAT);

        in_ready = 1'b0;
        unique case (state_q)
            ST_IDLE: begin
                in_ready = (!rst) && (fifo_level_q == 0) && (packer_count_q == 0);
                if (in_ready && !illegal_if_accept)
                    in_ready = input_feasible;
            end
            ST_ACTIVE: begin
                if (!packet_input_done_q) begin
                    in_ready = !rst;
                    if (!illegal_if_accept)
                        in_ready = input_feasible;
                end
            end
            ST_ERROR_DRAIN: begin
                in_ready = (!rst) && err_wait_last_q;
            end
            default: in_ready = 1'b0;
        endcase

        in_xfer = in_valid && in_ready && !rst;

        if (state_q == ST_ERROR_DRAIN && !err_wait_last_q) begin
            state_d = ST_IDLE;
        end

        if (in_xfer && (state_q == ST_ERROR_DRAIN)) begin
            if (in_last) err_wait_last_d = 1'b0;
        end

        if (in_xfer && ((state_q == ST_IDLE) || (state_q == ST_ACTIVE)) && illegal_if_accept) begin
            state_d             = ST_ERROR_DRAIN;
            err_wait_last_d     = !in_last;
            run_valid_d         = 1'b0;
            run_value_d         = 8'd0;
            run_len_d           = 8'd0;
            byte_count_d        = '0;
            packet_input_done_d = 1'b0;
            packer_last_d       = 1'b0;
        end

        if (in_xfer && ((state_q == ST_IDLE) || (state_q == ST_ACTIVE)) && !illegal_if_accept) begin
            if (state_q == ST_IDLE) begin
                state_d      = ST_ACTIVE;
                pkt_tag_d    = in_tag[TAG_WIDTH-1:0];
                byte_count_d = in_count;
            end else begin
                byte_count_d = byte_count_q + in_count;
            end

            run_valid_d = sim_run_valid;
            run_value_d = sim_run_value;
            run_len_d   = sim_run_len;

            if (need_push_from_input) begin
                if (fifo_can_push) begin
                    push_fifo  = 1'b1;
                    push_pairs = 128'd0;
                    for (i = 0; i < 8; i = i + 1) begin
                        push_pairs[16*i +: 16] = work_pairs[i];
                    end
                    push_count = 4'(MAX_OUTPUT_PAIRS_PER_BEAT);
                    push_last  = in_last && (rem_count == 0);
                    push_tag   = cur_tag;

                    packer_pairs_d = 128'd0;
                    packer_count_d = rem_count[3:0];
                    for (i = 0; i < 8; i = i + 1) begin
                        if (i < rem_count)
                            packer_pairs_d[16*i +: 16] = work_pairs[MAX_OUTPUT_PAIRS_PER_BEAT + i];
                    end
                    if (rem_count != 0)
                        packer_tag_d = cur_tag;
                    packer_last_d = in_last && (rem_count != 0);
                end
            end else begin
                packer_pairs_d = 128'd0;
                packer_count_d = work_count[3:0];
                for (i = 0; i < 8; i = i + 1) begin
                    if (i < work_count)
                        packer_pairs_d[16*i +: 16] = work_pairs[i];
                end
                if (work_count != 0)
                    packer_tag_d = cur_tag;
                packer_last_d = 1'b0;
            end

            if (in_last) begin
                packet_input_done_d = 1'b1;
                run_valid_d         = 1'b0;
                run_len_d           = 8'd0;
                run_value_d         = 8'd0;
            end else begin
                packet_input_done_d = 1'b0;
            end
        end

        if (!push_fifo && (state_q == ST_ACTIVE) && packet_input_done_q && (packer_count_q != 0) && fifo_can_push) begin
            push_fifo        = 1'b1;
            push_pairs       = packer_pairs_q;
            push_count       = packer_count_q;
            push_last        = packer_last_q;
            push_tag         = packer_tag_q;
            packer_pairs_d   = 128'd0;
            packer_count_d   = 4'd0;
            packer_last_d    = 1'b0;
        end

        if (!push_fifo && (state_q == ST_ERROR_DRAIN) && (packer_count_q != 0) && fifo_can_push) begin
            push_fifo        = 1'b1;
            push_pairs       = packer_pairs_q;
            push_count       = packer_count_q;
            push_last        = 1'b0;
            push_tag         = packer_tag_q;
            packer_pairs_d   = 128'd0;
            packer_count_d   = 4'd0;
            packer_last_d    = 1'b0;
        end

        if ((state_q == ST_ACTIVE) && pop_fifo && fifo_head_last) begin
            state_d             = ST_IDLE;
            packet_input_done_d = 1'b0;
            run_valid_d         = 1'b0;
            run_value_d         = 8'd0;
            run_len_d           = 8'd0;
            byte_count_d        = '0;
            pkt_tag_d           = '0;
            packer_last_d       = 1'b0;
        end

        unique case ({push_fifo, pop_fifo})
            2'b10: begin
                wr_ptr_d     = ptr_inc(wr_ptr_q);
                fifo_level_d = fifo_level_q + 1'b1;
            end
            2'b01: begin
                rd_ptr_d     = ptr_inc(rd_ptr_q);
                fifo_level_d = fifo_level_q - 1'b1;
            end
            2'b11: begin
                wr_ptr_d     = ptr_inc(wr_ptr_q);
                rd_ptr_d     = ptr_inc(rd_ptr_q);
                fifo_level_d = fifo_level_q;
            end
            default: begin
            end
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state_q             <= ST_IDLE;
            run_valid_q         <= 1'b0;
            run_value_q         <= 8'd0;
            run_len_q           <= 8'd0;
            pkt_tag_q           <= '0;
            byte_count_q        <= '0;
            packet_input_done_q <= 1'b0;
            packer_pairs_q      <= 128'd0;
            packer_count_q      <= 4'd0;
            packer_tag_q        <= '0;
            packer_last_q       <= 1'b0;
            err_wait_last_q     <= 1'b0;
            rd_ptr_q            <= '0;
            wr_ptr_q            <= '0;
            fifo_level_q        <= '0;
        end else begin
            state_q             <= state_d;
            run_valid_q         <= run_valid_d;
            run_value_q         <= run_value_d;
            run_len_q           <= run_len_d;
            pkt_tag_q           <= pkt_tag_d;
            byte_count_q        <= byte_count_d;
            packet_input_done_q <= packet_input_done_d;
            packer_pairs_q      <= packer_pairs_d;
            packer_count_q      <= packer_count_d;
            packer_tag_q        <= packer_tag_d;
            packer_last_q       <= packer_last_d;
            err_wait_last_q     <= err_wait_last_d;
            rd_ptr_q            <= rd_ptr_d;
            wr_ptr_q            <= wr_ptr_d;
            fifo_level_q        <= fifo_level_d;

            if (push_fifo) begin
                fifo_pairs_mem[wr_ptr_q] <= push_pairs;
                fifo_count_mem[wr_ptr_q] <= push_count;
                fifo_last_mem [wr_ptr_q] <= push_last;
                fifo_tag_mem  [wr_ptr_q] <= push_tag;
            end
        end
    end

endmodule
