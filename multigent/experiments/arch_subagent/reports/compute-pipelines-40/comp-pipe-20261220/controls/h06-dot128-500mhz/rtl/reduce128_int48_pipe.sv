module reduce128_int48_pipe #(
    parameter int LANES       = 128,
    parameter int PROD_W      = 32,
    parameter int ACC_W       = 48,
    parameter int TAG_W       = 16,
    parameter int PIPE_STAGES = 8
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         in_valid,
    output logic                         in_ready,
    input  logic [LANES*PROD_W-1:0]      prod_flat,
    input  logic [TAG_W-1:0]             in_tag,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic signed [ACC_W-1:0]      out_sum,
    output logic [TAG_W-1:0]             out_tag
);

    localparam int S0_ELEMS = LANES;
    localparam int S1_ELEMS = S0_ELEMS/2;
    localparam int S2_ELEMS = S1_ELEMS/2;
    localparam int S3_ELEMS = S2_ELEMS/2;
    localparam int S4_ELEMS = S3_ELEMS/2;
    localparam int S5_ELEMS = S4_ELEMS/2;
    localparam int S6_ELEMS = S5_ELEMS/2;

    localparam int BASE_STAGES  = 8;
    localparam int EXTRA_STAGES = PIPE_STAGES - BASE_STAGES; // legal by frozen contract: 0..8

    logic signed [ACC_W-1:0] s0 [0:S0_ELEMS-1];
    logic signed [ACC_W-1:0] s1 [0:S1_ELEMS-1];
    logic signed [ACC_W-1:0] s2 [0:S2_ELEMS-1];
    logic signed [ACC_W-1:0] s3 [0:S3_ELEMS-1];
    logic signed [ACC_W-1:0] s4 [0:S4_ELEMS-1];
    logic signed [ACC_W-1:0] s5 [0:S5_ELEMS-1];
    logic signed [ACC_W-1:0] s6 [0:S6_ELEMS-1];
    logic signed [ACC_W-1:0] s7;

    logic                    v_pipe [0:BASE_STAGES-1];
    logic [TAG_W-1:0]        t_pipe [0:BASE_STAGES-1];

    logic signed [ACC_W-1:0] extra_sum   [0:7];
    logic [TAG_W-1:0]        extra_tag   [0:7];
    logic                    extra_valid [0:7];

    logic                    internal_valid;
    logic signed [ACC_W-1:0] internal_sum;
    logic [TAG_W-1:0]        internal_tag;

    logic freeze_root;
    logic advance_root;
    logic accept;

    // Replicated local-advance tree (behaviorally identical) to reduce single-net fanout pressure.
    logic adv_l0_0, adv_l0_1, adv_l0_2, adv_l0_3;
    logic adv_s0, adv_s1, adv_s2, adv_s3, adv_s4, adv_s5, adv_s6, adv_s7, adv_meta, adv_extra;

    generate
        if (PIPE_STAGES == BASE_STAGES) begin : g_no_extra
            assign internal_valid = v_pipe[BASE_STAGES-1];
            assign internal_sum   = s7;
            assign internal_tag   = t_pipe[BASE_STAGES-1];
        end else begin : g_with_extra
            assign internal_valid = extra_valid[EXTRA_STAGES-1];
            assign internal_sum   = extra_sum[EXTRA_STAGES-1];
            assign internal_tag   = extra_tag[EXTRA_STAGES-1];
        end
    endgenerate

    assign freeze_root  = (!rst) && internal_valid && !out_ready;
    assign advance_root = (!rst) && !freeze_root;
    assign accept       = in_valid && advance_root;

    assign in_ready  = advance_root;
    assign out_valid = (!rst) && internal_valid;
    assign out_sum   = internal_sum;
    assign out_tag   = internal_tag;

    assign adv_l0_0 = advance_root;
    assign adv_l0_1 = advance_root;
    assign adv_l0_2 = advance_root;
    assign adv_l0_3 = advance_root;

    assign adv_s0    = adv_l0_0;
    assign adv_s1    = adv_l0_0;
    assign adv_s2    = adv_l0_1;
    assign adv_s3    = adv_l0_1;
    assign adv_s4    = adv_l0_2;
    assign adv_s5    = adv_l0_2;
    assign adv_s6    = adv_l0_3;
    assign adv_s7    = adv_l0_3;
    assign adv_meta  = adv_l0_1;
    assign adv_extra = adv_l0_2;

    integer i;
    always_ff @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < BASE_STAGES; i++) begin
                v_pipe[i] <= 1'b0;
                t_pipe[i] <= '0;
            end
            for (i = 0; i < 8; i++) begin
                extra_valid[i] <= 1'b0;
                extra_tag[i]   <= '0;
                extra_sum[i]   <= '0;
            end
        end else begin
            if (adv_s0) begin
                for (i = 0; i < S0_ELEMS; i++) begin
                    s0[i] <= $signed(prod_flat[PROD_W*i +: PROD_W]);
                end
            end

            if (adv_s1) begin
                for (i = 0; i < S1_ELEMS; i++) begin
                    s1[i] <= s0[2*i] + s0[2*i+1];
                end
            end

            if (adv_s2) begin
                for (i = 0; i < S2_ELEMS; i++) begin
                    s2[i] <= s1[2*i] + s1[2*i+1];
                end
            end

            if (adv_s3) begin
                for (i = 0; i < S3_ELEMS; i++) begin
                    s3[i] <= s2[2*i] + s2[2*i+1];
                end
            end

            if (adv_s4) begin
                for (i = 0; i < S4_ELEMS; i++) begin
                    s4[i] <= s3[2*i] + s3[2*i+1];
                end
            end

            if (adv_s5) begin
                for (i = 0; i < S5_ELEMS; i++) begin
                    s5[i] <= s4[2*i] + s4[2*i+1];
                end
            end

            if (adv_s6) begin
                for (i = 0; i < S6_ELEMS; i++) begin
                    s6[i] <= s5[2*i] + s5[2*i+1];
                end
            end

            if (adv_s7) begin
                s7 <= s6[0] + s6[1];
            end

            if (adv_meta) begin
                v_pipe[0] <= accept;
                t_pipe[0] <= in_tag;
                for (i = 1; i < BASE_STAGES; i++) begin
                    v_pipe[i] <= v_pipe[i-1];
                    t_pipe[i] <= t_pipe[i-1];
                end
            end

            if ((EXTRA_STAGES > 0) && adv_extra) begin
                extra_valid[0] <= v_pipe[BASE_STAGES-1];
                extra_tag[0]   <= t_pipe[BASE_STAGES-1];
                extra_sum[0]   <= s7;
                for (i = 1; i < EXTRA_STAGES; i++) begin
                    extra_valid[i] <= extra_valid[i-1];
                    extra_tag[i]   <= extra_tag[i-1];
                    extra_sum[i]   <= extra_sum[i-1];
                end
            end
        end
    end

endmodule
