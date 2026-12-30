module readout_arbiter #(
    parameter int P_ENGINES  = 3,
    parameter int P_RESULT_W = 64
) (
    input  logic                      clk,
    input  logic                      rst,
    input  logic                      req_valid,
    output logic                      req_ready,
    input  logic [1:0]                req_engine,
    input  logic [4:0]                req_row,
    input  logic [5:0]                req_col,
    output logic [P_ENGINES-1:0]      eng_read_req_valid,
    input  logic signed [P_ENGINES*48-1:0] eng_read_data,
    input  logic [P_ENGINES-1:0]      eng_busy,
    output logic                      rsp_valid,
    input  logic                      rsp_ready,
    output logic [P_RESULT_W-1:0]     rsp_payload,
    output logic                      rsp_error
);

    localparam int unsigned C_ROW_MAX = 32;
    localparam int unsigned C_COL_MAX = 48;

    logic hold_rsp;
    logic accept_req;
    logic legal_engine, legal_coord, req_illegal;

    logic signed [47:0] selected_data;
    logic [P_RESULT_W-1:0] req_payload_fmt;
    logic req_error_fmt;

    logic                  p1_valid, p2_valid;
    logic [P_RESULT_W-1:0] p1_payload, p2_payload;
    logic                  p1_error, p2_error;

    assign hold_rsp = rsp_valid && !rsp_ready;
    assign req_ready = !hold_rsp;
    assign accept_req = req_valid && req_ready;

    assign legal_engine = ($unsigned(req_engine) < $unsigned(P_ENGINES));
    assign legal_coord  = ($unsigned(req_row) < C_ROW_MAX) && ($unsigned(req_col) < C_COL_MAX);
    assign req_illegal  = !legal_engine || !legal_coord || (legal_engine && eng_busy[req_engine]);

    always_comb begin
        selected_data = '0;
        for (int e = 0; e < P_ENGINES; e++) begin
            if (req_engine == e[1:0]) selected_data = eng_read_data[e*48 +: 48];
        end
    end

    always_comb begin
        req_payload_fmt = '0;
        req_payload_fmt[47:0]  = selected_data;
        req_payload_fmt[63:48] = {16{selected_data[47]}};
        req_error_fmt = req_illegal;
        if (req_illegal) req_payload_fmt = '0;
    end

    always_comb begin
        eng_read_req_valid = '0;
        if (accept_req && legal_engine) eng_read_req_valid[req_engine] = 1'b1;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            p1_valid    <= 1'b0;
            p2_valid    <= 1'b0;
            p1_payload  <= '0;
            p2_payload  <= '0;
            p1_error    <= 1'b0;
            p2_error    <= 1'b0;
            rsp_valid   <= 1'b0;
            rsp_payload <= '0;
            rsp_error   <= 1'b0;
        end else if (!hold_rsp) begin
            rsp_valid   <= p2_valid;
            rsp_payload <= p2_payload;
            rsp_error   <= p2_error;

            p2_valid    <= p1_valid;
            p2_payload  <= p1_payload;
            p2_error    <= p1_error;

            p1_valid    <= accept_req;
            p1_payload  <= req_payload_fmt;
            p1_error    <= req_error_fmt;
        end
    end

endmodule
