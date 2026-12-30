module dotp64_pipeline_core #(
    parameter int LANES       = 64,
    parameter int LANE_W      = 16,
    parameter int TAG_W       = 16,
    parameter int SUM_W       = 48,
    parameter int PIPE_STAGES = 8
) (
    input  logic                          clk,
    input  logic                          rst,
    input  logic                          s_valid,
    output logic                          s_ready,
    input  logic [LANES*LANE_W-1:0]       s_a_flat,
    input  logic [LANES*LANE_W-1:0]       s_b_flat,
    input  logic [TAG_W-1:0]              s_tag,
    output logic                          m_valid,
    input  logic                          m_ready,
    output logic signed [SUM_W-1:0]       m_sum,
    output logic [TAG_W-1:0]              m_tag
);

    localparam int PROD_W = 2*LANE_W;

    logic signed [SUM_W-1:0] sum_pipe [0:PIPE_STAGES-1];
    logic [TAG_W-1:0]        tag_pipe [0:PIPE_STAGES-1];
    logic                    val_pipe [0:PIPE_STAGES-1];

    logic stall;
    integer i;

    function automatic logic signed [SUM_W-1:0] dotp_exact(
        input logic [LANES*LANE_W-1:0] a_vec,
        input logic [LANES*LANE_W-1:0] b_vec
    );
        logic signed [SUM_W-1:0] acc;
        logic signed [LANE_W-1:0] a_lane;
        logic signed [LANE_W-1:0] b_lane;
        logic signed [PROD_W-1:0] prod;
        integer j;
        begin
            acc = '0;
            for (j = 0; j < LANES; j = j + 1) begin
                a_lane = $signed(a_vec[j*LANE_W +: LANE_W]);
                b_lane = $signed(b_vec[j*LANE_W +: LANE_W]);
                prod   = a_lane * b_lane;
                acc    = acc + $signed({{(SUM_W-PROD_W){prod[PROD_W-1]}}, prod});
            end
            dotp_exact = acc;
        end
    endfunction

    assign stall   = val_pipe[PIPE_STAGES-1] && !m_ready;
    assign s_ready = !rst && !stall;

    assign m_valid = (!rst) && val_pipe[PIPE_STAGES-1];
    assign m_sum   = sum_pipe[PIPE_STAGES-1];
    assign m_tag   = tag_pipe[PIPE_STAGES-1];

    always_ff @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < PIPE_STAGES; i = i + 1) begin
                val_pipe[i] <= 1'b0;
            end
        end else if (!stall) begin
            val_pipe[0] <= s_valid;
            if (s_valid) begin
                sum_pipe[0] <= dotp_exact(s_a_flat, s_b_flat);
                tag_pipe[0] <= s_tag;
            end

            for (i = 1; i < PIPE_STAGES; i = i + 1) begin
                val_pipe[i] <= val_pipe[i-1];
                if (val_pipe[i-1]) begin
                    sum_pipe[i] <= sum_pipe[i-1];
                    tag_pipe[i] <= tag_pipe[i-1];
                end
            end
        end
    end

endmodule
