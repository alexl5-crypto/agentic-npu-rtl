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

    localparam int L0 = TAPS/2;
    localparam int L1 = L0/2;
    localparam int L2 = L1/2;
    localparam int L3 = L2/2;

    // Sample history: [channel][tap]
    logic signed [SAMPLE_WIDTH-1:0] sample_history_regs [0:CHANNELS-1][0:TAPS-1];

    // Stage valids
    logic s0_valid, s1_valid, s2_valid, s3_valid, s4_valid, s5_valid, s6_valid, s7_valid;

    // Stage readies
    logic s0_ready, s1_ready, s2_ready, s3_ready, s4_ready, s5_ready, s6_ready, s7_ready;

    // Localized transfer-enables
    logic load_s0, load_s1, load_s2, load_s3, load_s4, load_s5, load_s6, load_s7;
    logic do_hist;

    logic [CHANNELS-1:0] en_s0_lane, en_s1_lane, en_s2_lane, en_s3_lane;
    logic [CHANNELS-1:0] en_s4_lane, en_s5_lane, en_s6_lane, en_s7_lane;
    logic [CHANNELS-1:0] en_hist_lane;
    logic [TAPS-1:0]     en_s0_coeff;

    // s0: accepted beat unpack + aligned window
    logic signed [SAMPLE_WIDTH-1:0] s0_window [0:CHANNELS-1][0:TAPS-1];
    logic signed [COEFF_WIDTH-1:0]  s0_coeffs [0:TAPS-1];
    logic [TAG_WIDTH-1:0]           s0_tag;

    // s1: products
    logic signed [PRODUCT_WIDTH-1:0] s1_prod [0:CHANNELS-1][0:TAPS-1];
    logic [TAG_WIDTH-1:0]            s1_tag;

    // s2..s6: reductions
    logic signed [ACC_WIDTH-1:0] s2_sum [0:CHANNELS-1][0:L0-1];
    logic [TAG_WIDTH-1:0]        s2_tag;

    logic signed [ACC_WIDTH-1:0] s3_sum [0:CHANNELS-1][0:L1-1];
    logic [TAG_WIDTH-1:0]        s3_tag;

    logic signed [ACC_WIDTH-1:0] s4_sum [0:CHANNELS-1][0:L2-1];
    logic [TAG_WIDTH-1:0]        s4_tag;

    logic signed [ACC_WIDTH-1:0] s5_sum [0:CHANNELS-1][0:L3-1];
    logic [TAG_WIDTH-1:0]        s5_tag;

    logic signed [ACC_WIDTH-1:0] s6_sum [0:CHANNELS-1];
    logic [TAG_WIDTH-1:0]        s6_tag;

    // s7: packed output register payload
    logic signed [ACC_WIDTH-1:0] s7_out [0:CHANNELS-1];
    logic [TAG_WIDTH-1:0]        s7_tag;

    integer c, j, k;

    // Ready chain (elastic pipeline)
    always_comb begin
        s7_ready = (~s7_valid) | out_ready;
        s6_ready = (~s6_valid) | s7_ready;
        s5_ready = (~s5_valid) | s6_ready;
        s4_ready = (~s4_valid) | s5_ready;
        s3_ready = (~s3_valid) | s4_ready;
        s2_ready = (~s2_valid) | s3_ready;
        s1_ready = (~s1_valid) | s2_ready;
        s0_ready = (~s0_valid) | s1_ready;
    end

    assign in_ready  = (!rst) && s0_ready;
    assign out_valid = (!rst) && s7_valid;
    assign out_tag   = s7_tag;

    always_comb begin
        out_samples = '0;
        for (int ci = 0; ci < CHANNELS; ci++) begin
            out_samples[ci*ACC_WIDTH +: ACC_WIDTH] = s7_out[ci];
        end
    end

    // Local enable replication
    always_comb begin
        load_s0 = s0_ready && in_valid;
        load_s1 = s1_ready && s0_valid;
        load_s2 = s2_ready && s1_valid;
        load_s3 = s3_ready && s2_valid;
        load_s4 = s4_ready && s3_valid;
        load_s5 = s5_ready && s4_valid;
        load_s6 = s6_ready && s5_valid;
        load_s7 = s7_ready && s6_valid;
        do_hist = s0_ready && in_valid;

        for (int ri = 0; ri < CHANNELS; ri++) begin
            en_s0_lane[ri]  = load_s0;
            en_s1_lane[ri]  = load_s1;
            en_s2_lane[ri]  = load_s2;
            en_s3_lane[ri]  = load_s3;
            en_s4_lane[ri]  = load_s4;
            en_s5_lane[ri]  = load_s5;
            en_s6_lane[ri]  = load_s6;
            en_s7_lane[ri]  = load_s7;
            en_hist_lane[ri]= do_hist;
        end

        for (int rj = 0; rj < TAPS; rj++) begin
            en_s0_coeff[rj] = load_s0;
        end
    end

    // Sequential pipeline/state
    always_ff @(posedge clk) begin
        if (rst) begin
            s0_valid <= 1'b0;
            s1_valid <= 1'b0;
            s2_valid <= 1'b0;
            s3_valid <= 1'b0;
            s4_valid <= 1'b0;
            s5_valid <= 1'b0;
            s6_valid <= 1'b0;
            s7_valid <= 1'b0;

            s0_tag <= '0;
            s1_tag <= '0;
            s2_tag <= '0;
            s3_tag <= '0;
            s4_tag <= '0;
            s5_tag <= '0;
            s6_tag <= '0;
            s7_tag <= '0;

            for (c = 0; c < CHANNELS; c = c + 1) begin
                for (j = 0; j < TAPS; j = j + 1) begin
                    sample_history_regs[c][j] <= '0;
                    s0_window[c][j] <= '0;
                    s1_prod[c][j] <= '0;
                end
                for (j = 0; j < L0; j = j + 1) s2_sum[c][j] <= '0;
                for (j = 0; j < L1; j = j + 1) s3_sum[c][j] <= '0;
                for (j = 0; j < L2; j = j + 1) s4_sum[c][j] <= '0;
                for (j = 0; j < L3; j = j + 1) s5_sum[c][j] <= '0;
                s6_sum[c] <= '0;
                s7_out[c] <= '0;
            end
            for (j = 0; j < TAPS; j = j + 1) begin
                s0_coeffs[j] <= '0;
            end
        end else begin
            // s7 <= s6
            if (s7_ready) begin
                s7_valid <= s6_valid;
                if (s6_valid) begin
                    s7_tag <= s6_tag;
                    for (c = 0; c < CHANNELS; c = c + 1) begin
                        if (en_s7_lane[c]) begin
                            s7_out[c] <= s6_sum[c];
                        end
                    end
                end
            end

            // s6 <= s5 (2 -> 1)
            if (s6_ready) begin
                s6_valid <= s5_valid;
                if (s5_valid) begin
                    s6_tag <= s5_tag;
                    for (c = 0; c < CHANNELS; c = c + 1) begin
                        if (en_s6_lane[c]) begin
                            s6_sum[c] <= $signed(s5_sum[c][0]) + $signed(s5_sum[c][1]);
                        end
                    end
                end
            end

            // s5 <= s4 (4 -> 2)
            if (s5_ready) begin
                s5_valid <= s4_valid;
                if (s4_valid) begin
                    s5_tag <= s4_tag;
                    for (c = 0; c < CHANNELS; c = c + 1) begin
                        if (en_s5_lane[c]) begin
                            for (k = 0; k < L3; k = k + 1) begin
                                s5_sum[c][k] <= $signed(s4_sum[c][2*k]) + $signed(s4_sum[c][2*k+1]);
                            end
                        end
                    end
                end
            end

            // s4 <= s3 (8 -> 4)
            if (s4_ready) begin
                s4_valid <= s3_valid;
                if (s3_valid) begin
                    s4_tag <= s3_tag;
                    for (c = 0; c < CHANNELS; c = c + 1) begin
                        if (en_s4_lane[c]) begin
                            for (k = 0; k < L2; k = k + 1) begin
                                s4_sum[c][k] <= $signed(s3_sum[c][2*k]) + $signed(s3_sum[c][2*k+1]);
                            end
                        end
                    end
                end
            end

            // s3 <= s2 (16 -> 8)
            if (s3_ready) begin
                s3_valid <= s2_valid;
                if (s2_valid) begin
                    s3_tag <= s2_tag;
                    for (c = 0; c < CHANNELS; c = c + 1) begin
                        if (en_s3_lane[c]) begin
                            for (k = 0; k < L1; k = k + 1) begin
                                s3_sum[c][k] <= $signed(s2_sum[c][2*k]) + $signed(s2_sum[c][2*k+1]);
                            end
                        end
                    end
                end
            end

            // s2 <= s1 (32 -> 16)
            if (s2_ready) begin
                s2_valid <= s1_valid;
                if (s1_valid) begin
                    s2_tag <= s1_tag;
                    for (c = 0; c < CHANNELS; c = c + 1) begin
                        if (en_s2_lane[c]) begin
                            for (k = 0; k < L0; k = k + 1) begin
                                s2_sum[c][k] <= $signed(s1_prod[c][2*k]) + $signed(s1_prod[c][2*k+1]);
                            end
                        end
                    end
                end
            end

            // s1 <= s0 (multiply)
            if (s1_ready) begin
                s1_valid <= s0_valid;
                if (s0_valid) begin
                    s1_tag <= s0_tag;
                    for (c = 0; c < CHANNELS; c = c + 1) begin
                        if (en_s1_lane[c]) begin
                            for (j = 0; j < TAPS; j = j + 1) begin
                                s1_prod[c][j] <= $signed(s0_window[c][j]) * $signed(s0_coeffs[j]);
                            end
                        end
                    end
                end
            end

            // s0 <= input accept/unpack
            if (s0_ready) begin
                s0_valid <= in_valid;
                if (in_valid) begin
                    s0_tag <= in_tag;

                    for (j = 0; j < TAPS; j = j + 1) begin
                        if (en_s0_coeff[j]) begin
                            s0_coeffs[j] <= $signed(in_coeffs[j*COEFF_WIDTH +: COEFF_WIDTH]);
                        end
                    end

                    for (c = 0; c < CHANNELS; c = c + 1) begin
                        if (en_s0_lane[c]) begin
                            s0_window[c][0] <= $signed(in_samples[c*SAMPLE_WIDTH +: SAMPLE_WIDTH]);
                            for (j = 1; j < TAPS; j = j + 1) begin
                                s0_window[c][j] <= sample_history_regs[c][j-1];
                            end
                        end
                    end
                end
            end

            // History update only on accepted input beat
            if (do_hist) begin
                for (c = 0; c < CHANNELS; c = c + 1) begin
                    if (en_hist_lane[c]) begin
                        for (j = TAPS-1; j > 0; j = j - 1) begin
                            sample_history_regs[c][j] <= sample_history_regs[c][j-1];
                        end
                        sample_history_regs[c][0] <= $signed(in_samples[c*SAMPLE_WIDTH +: SAMPLE_WIDTH]);
                    end
                end
            end
        end
    end

endmodule
