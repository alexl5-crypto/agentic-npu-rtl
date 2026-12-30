module dot16_pipe #(
    parameter int LANES_PER_GROUP = 16,
    parameter int ELEM_W          = 16,
    parameter int TAG_W           = 12,
    parameter int SUM_W           = 48,
    parameter int CORE_LATENCY    = 6
) (
    input  logic                               clk,
    input  logic                               rst,
    input  logic                               in_fire,
    input  logic [LANES_PER_GROUP*ELEM_W-1:0] a_flat_in,
    input  logic [LANES_PER_GROUP*ELEM_W-1:0] b_flat_in,
    input  logic [TAG_W-1:0]                   tag_in,
    output logic                               out_valid,
    output logic signed [SUM_W-1:0]            sum_out,
    output logic [TAG_W-1:0]                   tag_out
);

    localparam int TREE_LANES = 16;
    localparam int PROD_W     = 2*ELEM_W;
    localparam int S1_W       = PROD_W + 1;
    localparam int S2_W       = S1_W + 1;
    localparam int S3_W       = S2_W + 1;
    localparam int S4_W       = S3_W + 1;
    localparam int EXTRA_LAT  = (CORE_LATENCY > 5) ? (CORE_LATENCY - 5) : 0;
    localparam int EXTRA_LEN  = (EXTRA_LAT > 0) ? EXTRA_LAT : 1;

    logic signed [ELEM_W-1:0] a_lane [0:TREE_LANES-1];
    logic signed [ELEM_W-1:0] b_lane [0:TREE_LANES-1];

    logic                      out_valid_int;
    logic signed [SUM_W-1:0]   sum_out_int;
    logic [TAG_W-1:0]          tag_out_int;

    // Retained function name per source-integrity constraints.
    function automatic logic signed [SUM_W-1:0] calc_dot (
        input logic [LANES_PER_GROUP*ELEM_W-1:0] a_vec,
        input logic [LANES_PER_GROUP*ELEM_W-1:0] b_vec
    );
        logic signed [SUM_W-1:0]       acc;
        logic signed [ELEM_W-1:0]      a_l;
        logic signed [ELEM_W-1:0]      b_l;
        logic signed [PROD_W-1:0]      prod;
        int i;
        begin
            acc = '0;
            for (i = 0; i < LANES_PER_GROUP; i++) begin
                a_l  = $signed(a_vec[(i*ELEM_W) +: ELEM_W]);
                b_l  = $signed(b_vec[(i*ELEM_W) +: ELEM_W]);
                prod = a_l * b_l;
                acc  = acc + $signed(prod);
            end
            calc_dot = acc;
        end
    endfunction

    function automatic logic signed [SUM_W-1:0] resize_s4_to_sum (
        input logic signed [S4_W-1:0] v
    );
        begin
            if (SUM_W >= S4_W)
                resize_s4_to_sum = {{(SUM_W-S4_W){v[S4_W-1]}}, v};
            else
                resize_s4_to_sum = v[SUM_W-1:0];
        end
    endfunction

    genvar gi;
    generate
        for (gi = 0; gi < TREE_LANES; gi++) begin : gen_lane_unpack
            if (gi < LANES_PER_GROUP) begin : gen_lane_live
                assign a_lane[gi] = $signed(a_flat_in[(gi*ELEM_W) +: ELEM_W]);
                assign b_lane[gi] = $signed(b_flat_in[(gi*ELEM_W) +: ELEM_W]);
            end else begin : gen_lane_pad
                assign a_lane[gi] = '0;
                assign b_lane[gi] = '0;
            end
        end
    endgenerate

    generate
        if (CORE_LATENCY >= 5) begin : gen_balanced_tree
            logic v0, v1, v2, v3, v4;
            logic [TAG_W-1:0] t0, t1, t2, t3, t4;

            logic signed [PROD_W-1:0] prod_reg [0:TREE_LANES-1];
            logic signed [S1_W-1:0]   s1_reg   [0:7];
            logic signed [S2_W-1:0]   s2_reg   [0:3];
            logic signed [S3_W-1:0]   s3_reg   [0:1];
            logic signed [S4_W-1:0]   s4_reg;

            logic                     tail_valid [0:EXTRA_LEN-1];
            logic signed [SUM_W-1:0] tail_sum   [0:EXTRA_LEN-1];
            logic [TAG_W-1:0]        tail_tag   [0:EXTRA_LEN-1];

            always_ff @(posedge clk) begin
                int i;
                int j;
                if (rst) begin
                    v0 <= 1'b0;
                    v1 <= 1'b0;
                    v2 <= 1'b0;
                    v3 <= 1'b0;
                    v4 <= 1'b0;
                    t0 <= '0;
                    t1 <= '0;
                    t2 <= '0;
                    t3 <= '0;
                    t4 <= '0;

                    for (i = 0; i < TREE_LANES; i++) prod_reg[i] <= '0;
                    for (i = 0; i < 8; i++)          s1_reg[i]   <= '0;
                    for (i = 0; i < 4; i++)          s2_reg[i]   <= '0;
                    for (i = 0; i < 2; i++)          s3_reg[i]   <= '0;
                    s4_reg <= '0;

                    for (i = 0; i < EXTRA_LEN; i++) begin
                        tail_valid[i] <= 1'b0;
                        tail_sum[i]   <= '0;
                        tail_tag[i]   <= '0;
                    end
                end else begin
                    v0 <= in_fire;
                    if (in_fire) begin
                        for (i = 0; i < TREE_LANES; i++) begin
                            prod_reg[i] <= a_lane[i] * b_lane[i];
                        end
                        t0 <= tag_in;
                    end

                    v1 <= v0;
                    if (v0) begin
                        for (j = 0; j < 8; j++) begin
                            s1_reg[j] <=
                                $signed({prod_reg[2*j][PROD_W-1],   prod_reg[2*j]}) +
                                $signed({prod_reg[2*j+1][PROD_W-1], prod_reg[2*j+1]});
                        end
                        t1 <= t0;
                    end

                    v2 <= v1;
                    if (v1) begin
                        for (j = 0; j < 4; j++) begin
                            s2_reg[j] <=
                                $signed({s1_reg[2*j][S1_W-1],   s1_reg[2*j]}) +
                                $signed({s1_reg[2*j+1][S1_W-1], s1_reg[2*j+1]});
                        end
                        t2 <= t1;
                    end

                    v3 <= v2;
                    if (v2) begin
                        for (j = 0; j < 2; j++) begin
                            s3_reg[j] <=
                                $signed({s2_reg[2*j][S2_W-1],   s2_reg[2*j]}) +
                                $signed({s2_reg[2*j+1][S2_W-1], s2_reg[2*j+1]});
                        end
                        t3 <= t2;
                    end

                    v4 <= v3;
                    if (v3) begin
                        s4_reg <=
                            $signed({s3_reg[0][S3_W-1], s3_reg[0]}) +
                            $signed({s3_reg[1][S3_W-1], s3_reg[1]});
                        t4 <= t3;
                    end

                    if (EXTRA_LAT > 0) begin
                        tail_valid[0] <= v4;
                        if (v4) begin
                            tail_sum[0] <= resize_s4_to_sum(s4_reg);
                            tail_tag[0] <= t4;
                        end

                        for (i = 1; i < EXTRA_LAT; i++) begin
                            tail_valid[i] <= tail_valid[i-1];
                            if (tail_valid[i-1]) begin
                                tail_sum[i] <= tail_sum[i-1];
                                tail_tag[i] <= tail_tag[i-1];
                            end
                        end
                    end
                end
            end

            if (EXTRA_LAT == 0) begin : gen_no_extra
                assign out_valid_int = v4;
                assign sum_out_int   = resize_s4_to_sum(s4_reg);
                assign tag_out_int   = t4;
            end else begin : gen_with_extra
                assign out_valid_int = tail_valid[EXTRA_LAT-1];
                assign sum_out_int   = tail_sum[EXTRA_LAT-1];
                assign tag_out_int   = tail_tag[EXTRA_LAT-1];
            end
        end else begin : gen_short_latency_fallback
            logic [CORE_LATENCY-1:0]         valid_pipe;
            logic signed [SUM_W-1:0]         sum_pipe [0:CORE_LATENCY-1];
            logic [TAG_W-1:0]                tag_pipe [0:CORE_LATENCY-1];

            always_ff @(posedge clk) begin
                int s;
                if (rst) begin
                    valid_pipe <= '0;
                    for (s = 0; s < CORE_LATENCY; s++) begin
                        sum_pipe[s] <= '0;
                        tag_pipe[s] <= '0;
                    end
                end else begin
                    valid_pipe[0] <= in_fire;
                    if (in_fire) begin
                        sum_pipe[0] <= calc_dot(a_flat_in, b_flat_in);
                        tag_pipe[0] <= tag_in;
                    end

                    for (s = 1; s < CORE_LATENCY; s++) begin
                        valid_pipe[s] <= valid_pipe[s-1];
                        if (valid_pipe[s-1]) begin
                            sum_pipe[s] <= sum_pipe[s-1];
                            tag_pipe[s] <= tag_pipe[s-1];
                        end
                    end
                end
            end

            assign out_valid_int = valid_pipe[CORE_LATENCY-1];
            assign sum_out_int   = sum_pipe[CORE_LATENCY-1];
            assign tag_out_int   = tag_pipe[CORE_LATENCY-1];
        end
    endgenerate

    assign out_valid = out_valid_int;
    assign sum_out   = sum_out_int;
    assign tag_out   = tag_out_int;

endmodule
