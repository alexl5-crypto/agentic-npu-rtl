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

    logic [CORE_LATENCY-1:0]         valid_pipe;
    logic signed [SUM_W-1:0]         sum_pipe [0:CORE_LATENCY-1];
    logic [TAG_W-1:0]                tag_pipe [0:CORE_LATENCY-1];

    function automatic logic signed [SUM_W-1:0] calc_dot (
        input logic [LANES_PER_GROUP*ELEM_W-1:0] a_vec,
        input logic [LANES_PER_GROUP*ELEM_W-1:0] b_vec
    );
        logic signed [SUM_W-1:0] acc;
        logic signed [ELEM_W-1:0] a_lane;
        logic signed [ELEM_W-1:0] b_lane;
        logic signed [(2*ELEM_W)-1:0] prod;
        int i;
        begin
            acc = '0;
            for (i = 0; i < LANES_PER_GROUP; i++) begin
                a_lane = $signed(a_vec[(i*ELEM_W) +: ELEM_W]);
                b_lane = $signed(b_vec[(i*ELEM_W) +: ELEM_W]);
                prod   = a_lane * b_lane;
                acc    = acc + $signed(prod);
            end
            calc_dot = acc;
        end
    endfunction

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

    assign out_valid = valid_pipe[CORE_LATENCY-1];
    assign sum_out   = sum_pipe[CORE_LATENCY-1];
    assign tag_out   = tag_pipe[CORE_LATENCY-1];

endmodule
