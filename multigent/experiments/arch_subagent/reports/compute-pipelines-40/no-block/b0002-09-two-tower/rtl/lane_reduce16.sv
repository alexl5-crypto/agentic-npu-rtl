module lane_reduce16 #(
    parameter int REDUCE_PIPE_STAGES = 5
) (
    input  logic                   clk,
    input  logic                   rst,
    input  logic                   in_valid,
    input  logic signed [16*32-1:0] prod_lanes,
    output logic                   out_valid,
    output logic signed [39:0]     out_sum
);

    function automatic logic signed [39:0] sx32(input logic signed [31:0] v);
        sx32 = {{8{v[31]}}, v};
    endfunction

    logic signed [31:0] p [0:15];
    always_comb begin
        for (int i = 0; i < 16; i++) begin
            p[i] = $signed(prod_lanes[(i*32) +: 32]);
        end
    end

    generate
        if (REDUCE_PIPE_STAGES == 1) begin : g_ps1
            logic signed [39:0] l1 [0:7];
            logic signed [39:0] l2 [0:3];
            logic signed [39:0] l3 [0:1];
            logic signed [39:0] l4;

            always_comb begin
                for (int i = 0; i < 8; i++) begin
                    l1[i] = sx32(p[2*i]) + sx32(p[2*i+1]);
                end
                for (int i = 0; i < 4; i++) begin
                    l2[i] = l1[2*i] + l1[2*i+1];
                end
                l3[0] = l2[0] + l2[1];
                l3[1] = l2[2] + l2[3];
                l4    = l3[0] + l3[1];
            end

            always_ff @(posedge clk) begin
                if (rst) begin
                    out_valid <= 1'b0;
                    out_sum   <= '0;
                end else begin
                    out_valid <= in_valid;
                    out_sum   <= l4;
                end
            end
        end else if (REDUCE_PIPE_STAGES == 2) begin : g_ps2
            logic signed [39:0] c1 [0:7];
            logic signed [39:0] c2 [0:3];
            logic signed [39:0] r2 [0:3];
            logic               v1;

            always_comb begin
                for (int i = 0; i < 8; i++) begin
                    c1[i] = sx32(p[2*i]) + sx32(p[2*i+1]);
                end
                for (int i = 0; i < 4; i++) begin
                    c2[i] = c1[2*i] + c1[2*i+1];
                end
            end

            always_ff @(posedge clk) begin
                if (rst) begin
                    for (int i = 0; i < 4; i++) r2[i] <= '0;
                    v1       <= 1'b0;
                    out_valid <= 1'b0;
                    out_sum   <= '0;
                end else begin
                    for (int i = 0; i < 4; i++) r2[i] <= c2[i];
                    v1       <= in_valid;
                    out_valid <= v1;
                    out_sum   <= (r2[0] + r2[1]) + (r2[2] + r2[3]);
                end
            end
        end else if (REDUCE_PIPE_STAGES == 3) begin : g_ps3
            logic signed [39:0] r1 [0:7];
            logic signed [39:0] r2 [0:3];
            logic               v1, v2;

            always_ff @(posedge clk) begin
                if (rst) begin
                    for (int i = 0; i < 8; i++) r1[i] <= '0;
                    for (int i = 0; i < 4; i++) r2[i] <= '0;
                    v1       <= 1'b0;
                    v2       <= 1'b0;
                    out_valid <= 1'b0;
                    out_sum   <= '0;
                end else begin
                    for (int i = 0; i < 8; i++) begin
                        r1[i] <= sx32(p[2*i]) + sx32(p[2*i+1]);
                    end
                    v1 <= in_valid;

                    for (int i = 0; i < 4; i++) begin
                        r2[i] <= r1[2*i] + r1[2*i+1];
                    end
                    v2 <= v1;

                    out_valid <= v2;
                    out_sum   <= (r2[0] + r2[1]) + (r2[2] + r2[3]);
                end
            end
        end else begin : g_ps4p
            logic signed [39:0] r1 [0:7];
            logic signed [39:0] r2 [0:3];
            logic signed [39:0] r3 [0:1];
            logic signed [39:0] r4;
            logic               v1, v2, v3, v4;

            always_ff @(posedge clk) begin
                if (rst) begin
                    for (int i = 0; i < 8; i++) r1[i] <= '0;
                    for (int i = 0; i < 4; i++) r2[i] <= '0;
                    for (int i = 0; i < 2; i++) r3[i] <= '0;
                    r4 <= '0;
                    v1 <= 1'b0;
                    v2 <= 1'b0;
                    v3 <= 1'b0;
                    v4 <= 1'b0;
                end else begin
                    for (int i = 0; i < 8; i++) begin
                        r1[i] <= sx32(p[2*i]) + sx32(p[2*i+1]);
                    end
                    v1 <= in_valid;

                    for (int i = 0; i < 4; i++) begin
                        r2[i] <= r1[2*i] + r1[2*i+1];
                    end
                    v2 <= v1;

                    r3[0] <= r2[0] + r2[1];
                    r3[1] <= r2[2] + r2[3];
                    v3    <= v2;

                    r4 <= r3[0] + r3[1];
                    v4 <= v3;
                end
            end

            if (REDUCE_PIPE_STAGES == 4) begin : g_ps4_exact
                assign out_sum   = r4;
                assign out_valid = v4;
            end else begin : g_ps4_plus_delay
                logic signed [39:0] dsum [0:REDUCE_PIPE_STAGES-5];
                logic               dval [0:REDUCE_PIPE_STAGES-5];

                always_ff @(posedge clk) begin
                    if (rst) begin
                        for (int i = 0; i <= REDUCE_PIPE_STAGES-5; i++) begin
                            dsum[i] <= '0;
                            dval[i] <= 1'b0;
                        end
                    end else begin
                        dsum[0] <= r4;
                        dval[0] <= v4;
                        for (int i = 1; i <= REDUCE_PIPE_STAGES-5; i++) begin
                            dsum[i] <= dsum[i-1];
                            dval[i] <= dval[i-1];
                        end
                    end
                end

                assign out_sum   = dsum[REDUCE_PIPE_STAGES-5];
                assign out_valid = dval[REDUCE_PIPE_STAGES-5];
            end
        end
    endgenerate

endmodule
