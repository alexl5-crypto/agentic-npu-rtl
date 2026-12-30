module readout_arbiter #(
    parameter int P_ENGINES  = 3,
    parameter int P_RESULT_W = 64,
    parameter int P_M        = 32,
    parameter int P_N        = 48
) (
    input  logic                      clk,
    input  logic                      rst,
    input  logic                      req_valid,
    output logic                      req_ready,
    input  logic [1:0]                req_engine,
    output logic [P_ENGINES-1:0]      eng_read_req_valid,
    input  logic signed [P_ENGINES*48-1:0] eng_read_data,
    input  logic [P_ENGINES-1:0]      eng_read_data_valid,
    input  logic [P_ENGINES-1:0]      eng_read_error,
    output logic                      rsp_valid,
    input  logic                      rsp_ready,
    output logic [P_RESULT_W-1:0]     rsp_payload,
    output logic                      rsp_error
);
    localparam int ROW_MERGES = $clog2((P_M + 3) / 4);
    localparam int COL_MERGES = $clog2((P_N + 3) / 4);
    localparam int STAGES = 1 + (ROW_MERGES > COL_MERGES ? ROW_MERGES : COL_MERGES);

    logic accept_req, invalid_engine;
    logic [STAGES-1:0] pending_valid;
    logic [1:0] pending_engine [STAGES];
    logic signed [47:0] selected_word;
    logic selected_valid, selected_error, result_valid, result_error;
    logic [P_RESULT_W-1:0] result_word;

    assign accept_req = !rst && req_valid && req_ready;

    for (genvar e = 0; e < P_ENGINES; e++) begin : g_route
        // Only acceptance and the requested destination control dispatch.
        assign eng_read_req_valid[e] = accept_req && req_engine == 2'(e);
    end

    always_ff @(posedge clk) begin
        pending_valid[0] <= accept_req;
        pending_engine[0] <= req_engine;
        for (int i = 1; i < STAGES; i++) begin
            pending_valid[i] <= !rst && pending_valid[i-1];
            pending_engine[i] <= pending_engine[i-1];
        end
    end

    always_comb begin
        selected_word = '0;
        selected_valid = 1'b0;
        selected_error = 1'b0;
        for (int i = 0; i < P_ENGINES; i++) begin
            if (pending_engine[STAGES-1] == 2'(i)) begin
                selected_word = $signed(eng_read_data[i*48 +: 48]);
                selected_valid = eng_read_data_valid[i];
                selected_error = eng_read_error[i];
            end
        end
    end
    assign invalid_engine = ({1'b0, pending_engine[STAGES-1]} >= 3'(P_ENGINES));
    assign result_valid = pending_valid[STAGES-1] && (invalid_engine || selected_valid);
    assign result_error = invalid_engine || selected_error;
    assign result_word = result_error ? '0 : P_RESULT_W'(selected_word);

    cp_credit_sink #(.DATA_W(P_RESULT_W + 1), .DEPTH(16)) u_response (
        .clk(clk), .rst(rst), .reserve_valid(req_valid), .reserve_ready(req_ready),
        .result_valid(result_valid), .result_data({result_error, result_word}),
        .out_valid(rsp_valid), .out_ready(rsp_ready), .out_data({rsp_error, rsp_payload})
    );
endmodule
