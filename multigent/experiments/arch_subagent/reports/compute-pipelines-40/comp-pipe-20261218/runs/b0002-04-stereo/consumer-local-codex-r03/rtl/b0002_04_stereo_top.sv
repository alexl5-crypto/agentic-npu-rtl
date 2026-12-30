module b0002_04_stereo_top #(
    parameter int ENGINE_COUNT       = 2,
    parameter int ROWS               = 40,
    parameter int COLS               = 56,
    parameter int K                  = 96,
    parameter int LANES_PER_LOAD     = 32,
    parameter int A_BANKS            = 1,
    parameter int B_BANKS            = 1,
    parameter int READ_RESP_LATENCY  = 2
) (
    input  logic                    clk,
    input  logic                    rst,

    input  logic                    load_cmd_valid,
    output logic                    load_cmd_ready,
    input  logic [31:0]             load_cmd_payload,

    input  logic                    load_data_valid,
    output logic                    load_data_ready,
    input  logic [511:0]            load_data_payload,

    input  logic                    start_cmd_valid,
    output logic                    start_cmd_ready,
    input  logic [31:0]             start_cmd_payload,

    input  logic                    result_req_valid,
    output logic                    result_req_ready,
    input  logic [31:0]             result_req_payload,

    output logic                    result_rsp_valid,
    input  logic                    result_rsp_ready,
    output logic [63:0]             result_rsp_payload,

    output logic [ENGINE_COUNT-1:0] engine_busy,
    output logic [ENGINE_COUNT-1:0] engine_done,
    output logic                    error_sticky
);
    wire [1:0] ld_engine=load_cmd_payload[1:0];
    wire [1:0] operand=load_cmd_payload[3:2];
    wire [5:0] lane_group=load_cmd_payload[9:4];
    wire [11:0] depth=load_cmd_payload[21:10];
    wire [1:0] mask=start_cmd_payload[1:0];
    wire [1:0] clear_mask=start_cmd_payload[3:2];
    wire [1:0] req_engine=result_req_payload[1:0];
    wire [5:0] req_row=result_req_payload[7:2];
    wire [5:0] req_col=result_req_payload[13:8];

    logic start_block,pending,owner;
    wire [1:0] reply_valid;
    wire [63:0] reply_data [0:1];

    // The metadata and 512-bit beat commit on the same handshake edge.
    // No one-cycle-old valid can write a new beat to the preceding engine.
    wire can_load=!rst && (ld_engine[1] || !engine_busy[ld_engine[0]]);
    assign load_cmd_ready=can_load && load_data_valid;
    assign load_data_ready=can_load && load_cmd_valid;
    wire load_pair=load_data_valid && load_cmd_valid;
    wire legal_load=!ld_engine[1] && !operand[1] && lane_group<2 && depth<12'(K);

    assign start_cmd_ready=!rst && !start_block;
    wire start_accept=start_cmd_valid && start_cmd_ready;
    wire legal_start=(mask!=0) && !(|(mask & (engine_busy | start_cmd_payload[5:4] |
                                                  start_cmd_payload[7:6])));
    wire launch=start_accept && legal_start;

    assign result_req_ready=!rst && !pending;
    wire read_accept=result_req_valid && result_req_ready;
    wire read_ok=!req_engine[1] && req_row<6'(ROWS) && req_col<6'(COLS) &&
                 engine_done[req_engine[0]] && !engine_busy[req_engine[0]];
    assign result_rsp_valid=!rst && pending && reply_valid[owner];
    assign result_rsp_payload=reply_data[owner];
    always_ff @(posedge clk) begin
        if(rst) begin
            pending<=0;
            owner<=0;
            start_block<=0;
            error_sticky<=0;
        end else begin
            start_block<=start_accept;
            if(read_accept && read_ok) begin
                pending<=1;
                owner<=req_engine[0];
            end else if(result_rsp_valid && result_rsp_ready) pending<=0;
            if((load_pair && (!can_load || !legal_load)) ||
               (start_accept && !legal_start) || (read_accept && !read_ok))
                error_sticky<=1;
        end
    end

    for(genvar e=0;e<ENGINE_COUNT;e++) begin : g_eng
        wire write_here=!rst && load_pair && legal_load && (ld_engine[0]==e[0]) && !engine_busy[e];
        cp_p3_stereo_engine #(.ROWS(ROWS),.COLS(COLS),.K(K),
            .RUN_EDGES(K+ROWS+COLS),.PAD_COLUMNS(1)) u_engine (
            .clk,.rst,.wr(write_here),.operand_b(operand[0]),.group_hi(lane_group[0]),
            .addr(depth[$clog2(K)-1:0]),.load_data(load_data_payload),
            .launch(launch && mask[e]),.fresh(clear_mask[e]),
            .busy(engine_busy[e]),.done(engine_done[e]),
            .read_fire(read_accept && read_ok && req_engine[0]==e[0]),
            .read_index({req_row,req_col}),
            .response_valid(reply_valid[e]),.response_ready(pending && owner==e[0] && result_rsp_ready),
            .response(reply_data[e]));
    end
endmodule
