module argmax96_pipeline #(
    parameter int LANES = 96,
    parameter int VALUE_W = 16,
    parameter int TAG_W = 16,
    parameter int INDEX_W = 8,
    parameter int PIPE_STAGES = 7
) (
    input  logic                           clk,
    input  logic                           rst,
    input  logic                           in_valid,
    output logic                           in_ready,
    input  logic [LANES*VALUE_W-1:0]       in_values_flat,
    input  logic [TAG_W-1:0]               in_tag,
    output logic                           out_valid,
    input  logic                           out_ready,
    output logic signed [VALUE_W-1:0]      out_max,
    output logic [INDEX_W-1:0]             out_index,
    output logic [TAG_W-1:0]               out_tag
);

    typedef struct packed {
        logic signed [VALUE_W-1:0] val;
        logic [INDEX_W-1:0]        idx;
    } cand_t;

    function automatic cand_t pick_winner_raw(
        input logic signed [VALUE_W-1:0] va,
        input logic [INDEX_W-1:0]        ia,
        input logic signed [VALUE_W-1:0] vb,
        input logic [INDEX_W-1:0]        ib
    );
        cand_t w;
        begin
            if (va > vb) begin
                w.val = va;
                w.idx = ia;
            end else if (va < vb) begin
                w.val = vb;
                w.idx = ib;
            end else if (ia <= ib) begin
                w.val = va;
                w.idx = ia;
            end else begin
                w.val = vb;
                w.idx = ib;
            end
            return w;
        end
    endfunction

    cand_t s0_from_in [0:47];
    cand_t s1_from0   [0:23];
    cand_t s2_from1   [0:11];
    cand_t s3_from2   [0:5];
    cand_t s4_from3   [0:2];
    cand_t s5_from4   [0:1];
    cand_t s6_from5;

    cand_t s0_reg [0:47];
    cand_t s1_reg [0:23];
    cand_t s2_reg [0:11];
    cand_t s3_reg [0:5];
    cand_t s4_reg [0:2];
    cand_t s5_reg [0:1];
    cand_t s6_reg;

    logic [TAG_W-1:0] tag0, tag1, tag2, tag3, tag4, tag5, tag6;
    logic             v0, v1, v2, v3, v4, v5, v6;
    logic             r0, r1, r2, r3, r4, r5, r6;

    // Bank-local replicated enables for large register banks.
    (* keep = "true", max_fanout = 16 *) logic ce_s0_b0, ce_s0_b1, ce_s0_b2, ce_s0_b3;
    (* keep = "true", max_fanout = 16 *) logic ce_s1_b0, ce_s1_b1, ce_s1_b2, ce_s1_b3;

    always_comb begin
        for (int i = 0; i < 48; i++) begin
            s0_from_in[i] = pick_winner_raw(
                $signed(in_values_flat[((2*i)+0)*VALUE_W +: VALUE_W]),
                INDEX_W'((2*i)+0),
                $signed(in_values_flat[((2*i)+1)*VALUE_W +: VALUE_W]),
                INDEX_W'((2*i)+1)
            );
        end

        for (int i = 0; i < 24; i++) begin
            s1_from0[i] = pick_winner_raw(
                s0_reg[(2*i)+0].val, s0_reg[(2*i)+0].idx,
                s0_reg[(2*i)+1].val, s0_reg[(2*i)+1].idx
            );
        end

        for (int i = 0; i < 12; i++) begin
            s2_from1[i] = pick_winner_raw(
                s1_reg[(2*i)+0].val, s1_reg[(2*i)+0].idx,
                s1_reg[(2*i)+1].val, s1_reg[(2*i)+1].idx
            );
        end

        for (int i = 0; i < 6; i++) begin
            s3_from2[i] = pick_winner_raw(
                s2_reg[(2*i)+0].val, s2_reg[(2*i)+0].idx,
                s2_reg[(2*i)+1].val, s2_reg[(2*i)+1].idx
            );
        end

        for (int i = 0; i < 3; i++) begin
            s4_from3[i] = pick_winner_raw(
                s3_reg[(2*i)+0].val, s3_reg[(2*i)+0].idx,
                s3_reg[(2*i)+1].val, s3_reg[(2*i)+1].idx
            );
        end

        s5_from4[0] = pick_winner_raw(
            s4_reg[0].val, s4_reg[0].idx,
            s4_reg[1].val, s4_reg[1].idx
        );
        s5_from4[1] = s4_reg[2];

        s6_from5 = pick_winner_raw(
            s5_reg[0].val, s5_reg[0].idx,
            s5_reg[1].val, s5_reg[1].idx
        );
    end

    always_comb begin
        r6 = (~v6) || out_ready;
        r5 = (~v5) || r6;
        r4 = (~v4) || r5;
        r3 = (~v3) || r4;
        r2 = (~v2) || r3;
        r1 = (~v1) || r2;
        r0 = (~v0) || r1;

        // Replicated local CE nets (identical logic, bank-scoped fanout).
        ce_s0_b0 = r0;
        ce_s0_b1 = r0;
        ce_s0_b2 = r0;
        ce_s0_b3 = r0;

        ce_s1_b0 = r1;
        ce_s1_b1 = r1;
        ce_s1_b2 = r1;
        ce_s1_b3 = r1;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            v0 <= 1'b0;
            v1 <= 1'b0;
            v2 <= 1'b0;
            v3 <= 1'b0;
            v4 <= 1'b0;
            v5 <= 1'b0;
            v6 <= 1'b0;
        end else begin
            if (r6) begin
                v6 <= v5;
                if (v5) begin
                    s6_reg <= s6_from5;
                    tag6   <= tag5;
                end
            end

            if (r5) begin
                v5 <= v4;
                if (v4) begin
                    for (int i = 0; i < 2; i++) begin
                        s5_reg[i] <= s5_from4[i];
                    end
                    tag5 <= tag4;
                end
            end

            if (r4) begin
                v4 <= v3;
                if (v3) begin
                    for (int i = 0; i < 3; i++) begin
                        s4_reg[i] <= s4_from3[i];
                    end
                    tag4 <= tag3;
                end
            end

            if (r3) begin
                v3 <= v2;
                if (v2) begin
                    for (int i = 0; i < 6; i++) begin
                        s3_reg[i] <= s3_from2[i];
                    end
                    tag3 <= tag2;
                end
            end

            if (r2) begin
                v2 <= v1;
                if (v1) begin
                    for (int i = 0; i < 12; i++) begin
                        s2_reg[i] <= s2_from1[i];
                    end
                    tag2 <= tag1;
                end
            end

            if (r1) begin
                v1 <= v0;
                if (v0) begin
                    tag1 <= tag0;
                end
            end

            if (ce_s1_b0 && v0) begin
                for (int i = 0; i < 6; i++) begin
                    s1_reg[i] <= s1_from0[i];
                end
            end
            if (ce_s1_b1 && v0) begin
                for (int i = 6; i < 12; i++) begin
                    s1_reg[i] <= s1_from0[i];
                end
            end
            if (ce_s1_b2 && v0) begin
                for (int i = 12; i < 18; i++) begin
                    s1_reg[i] <= s1_from0[i];
                end
            end
            if (ce_s1_b3 && v0) begin
                for (int i = 18; i < 24; i++) begin
                    s1_reg[i] <= s1_from0[i];
                end
            end

            if (r0) begin
                v0 <= in_valid;
                if (in_valid) begin
                    tag0 <= in_tag;
                end
            end

            if (ce_s0_b0 && in_valid) begin
                for (int i = 0; i < 12; i++) begin
                    s0_reg[i] <= s0_from_in[i];
                end
            end
            if (ce_s0_b1 && in_valid) begin
                for (int i = 12; i < 24; i++) begin
                    s0_reg[i] <= s0_from_in[i];
                end
            end
            if (ce_s0_b2 && in_valid) begin
                for (int i = 24; i < 36; i++) begin
                    s0_reg[i] <= s0_from_in[i];
                end
            end
            if (ce_s0_b3 && in_valid) begin
                for (int i = 36; i < 48; i++) begin
                    s0_reg[i] <= s0_from_in[i];
                end
            end
        end
    end

    assign in_ready  = (~rst) && r0;
    assign out_valid = (~rst) && v6;
    assign out_max   = s6_reg.val;
    assign out_index = s6_reg.idx;
    assign out_tag   = tag6;

endmodule
