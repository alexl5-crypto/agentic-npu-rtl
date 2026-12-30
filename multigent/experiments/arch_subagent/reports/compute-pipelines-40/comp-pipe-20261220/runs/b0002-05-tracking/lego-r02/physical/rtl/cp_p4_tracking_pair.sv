// Two independent 48x48 grids, with one reserved response across the pair.
// Accept legal reads only against an existing result. An invalid request can
// be returned as a tagged error response if the parent interface requires it.
module cp_p4_tracking_pair #(
    parameter int K = 64, RUN_EDGES = 161, RESPONSE_EDGES = 9,
    parameter bit PREPARE = 1
) (
    input logic clk, rst,
    input logic [1:0] launch, wr,
    input logic fresh, operand_b, group_hi,
    input logic [$clog2(K)-1:0] addr,
    input logic [511:0] load_data,
    output logic [1:0] busy, done,
    input logic read_fire, read_bad, read_engine,
    input logic [5:0] read_row, read_col,
    output logic occupied, reply_valid, reply_error,
    input logic reply_ready,
    output logic [63:0] reply_data
);
    // The local tree registers its coordinate at T, samples the old array
    // at T+1 and emits at T+7. Use a single 64-bit return pipeline to match
    // the parent protocol. Only the held output register sees backpressure.
    localparam int EXTRA = RESPONSE_EDGES-7;
    wire [1:0] valid;
    wire [63:0] words[2];
    for (genvar e=0; e<2; e++) begin : grid
        wire engine_busy,engine_done;
        wire issue;
        if (PREPARE) begin : startup
            logic accepted;
            always_ff @(posedge clk) accepted <= !rst && launch[e];
            assign issue = accepted;
            assign busy[e] = accepted || engine_busy;
            assign done[e] = !accepted && engine_done;
        end else begin : direct
            assign issue = launch[e];
            assign busy[e] = engine_busy;
            assign done[e] = engine_done;
        end
        cp_wave_stereo_engine #(
            .ROWS(48),.COLS(48),.K(K),.RUN_EDGES(RUN_EDGES-int'(PREPARE)),
            .PAD_COLUMNS(1'b1)
        ) engine (
            .clk,.rst,.wr(wr[e]),.operand_b,.group_hi,.addr,.load_data,
            .launch(issue),.fresh(PREPARE ? 1'b1 : fresh),
            .busy(engine_busy),.done(engine_done),
            .read_fire(read_fire && !read_bad && read_engine==e[0]),
            .read_index({read_row,read_col}),.response_valid(valid[e]),
            .response_ready(1'b1),.response(words[e]));
    end

    logic owner;
    logic [EXTRA-2:0] valid_pipe;
    logic [63:0] data_pipe[EXTRA-1];
    always_ff @(posedge clk) begin
        if (read_fire) owner <= read_engine;
        data_pipe[0] <= words[owner];
        for (int s=1; s<EXTRA-1; s++) data_pipe[s] <= data_pipe[s-1];
        if (rst) begin
            occupied <= 0;
            reply_valid <= 0;
            reply_error <= 0;
            valid_pipe <= '0;
        end else begin
            valid_pipe[0] <= |valid;
            for (int s=1; s<EXTRA-1; s++) valid_pipe[s] <= valid_pipe[s-1];
            if (read_fire) begin
                occupied <= 1;
                if (read_bad) begin
                    reply_valid <= 1;
                    reply_error <= 1;
                    reply_data <= '0;
                end
            end else if (valid_pipe[EXTRA-2]) begin
                reply_valid <= 1;
                reply_error <= 0;
                reply_data <= data_pipe[EXTRA-2];
            end else if (reply_valid && reply_ready) begin
                occupied <= 0;
                reply_valid <= 0;
                reply_error <= 0;
            end
        end
    end
    if (RESPONSE_EDGES < 9 || RUN_EDGES < K + 96 + int'(PREPARE)) begin : invalid
        initial $fatal(1,"Response latency or compute drain too short");
    end
endmodule
