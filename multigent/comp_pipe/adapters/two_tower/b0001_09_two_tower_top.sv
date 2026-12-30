module b0001_09_two_tower_top #(
    parameter int NUM_ENGINES         = 2,
    parameter int ROWS                = 128,
    parameter int LANES               = 16,
    parameter int K                   = 512,
    parameter int K_WORDS             = 32,
    parameter int LOAD_DATA_WIDTH     = 512,
    parameter int RESULT_DATA_WIDTH   = 64,
    parameter int ACC_WIDTH           = 48,
    parameter int COMPUTE_PIPE_STAGES = 6,
    parameter int READ_RESP_LATENCY   = 2
) (
    input  logic                                clk,
    input  logic                                rst,

    input  logic                                load_valid,
    output logic                                load_ready,
    input  logic [LOAD_DATA_WIDTH-1:0]          load_data,
    input  logic [$clog2(NUM_ENGINES)-1:0]      load_engine_id,
    input  logic                                load_operand_sel,
    input  logic [$clog2(ROWS)-1:0]             load_group_idx,
    input  logic [$clog2(K_WORDS)-1:0]          load_addr,

    input  logic                                cmd_valid,
    output logic                                cmd_ready,
    input  logic [NUM_ENGINES-1:0]              cmd_payload,

    input  logic                                read_req_valid,
    output logic                                read_req_ready,
    input  logic [$clog2(NUM_ENGINES)+$clog2(ROWS)-1:0] read_req_payload,

    output logic                                resp_valid,
    input  logic                                resp_ready,
    output logic [RESULT_DATA_WIDTH-1:0]        resp_payload,

    output logic [NUM_ENGINES-1:0]              busy_vec,
    output logic [NUM_ENGINES-1:0]              done_vec,
    output logic                                error_sticky
);

    localparam int ENG_W = $clog2(NUM_ENGINES);
    localparam int ROW_W = $clog2(ROWS);
    localparam int DLY_W = $clog2(READ_RESP_LATENCY + 1);

    logic [NUM_ENGINES-1:0] eng_start_pulse;
    logic [NUM_ENGINES-1:0] eng_load_valid;
    logic [NUM_ENGINES-1:0] eng_busy;
    logic [NUM_ENGINES-1:0] eng_done;
    logic [NUM_ENGINES-1:0] eng_err;

    logic [NUM_ENGINES-1:0] eng_read_req_valid;
    logic [NUM_ENGINES-1:0] eng_read_req_ready;
    logic [NUM_ENGINES-1:0] eng_read_resp_valid;
    logic signed [47:0]     eng_read_resp_data [0:NUM_ENGINES-1];

    logic [ENG_W-1:0] load_engine_id_q;
    logic [ENG_W-1:0] req_engine;
    logic [ROW_W-1:0] req_row;

    logic             load_id_valid;
    logic             load_target_idle;
    logic             load_fire;
    logic             cmd_fire;
    logic             req_engine_valid;
    logic             req_fire;

    logic             rd_pending;
    logic             rd_wait_engine;
    logic [ENG_W-1:0] rd_engine;
    logic [ROW_W-1:0] rd_row;
    logic [DLY_W-1:0] rd_delay_cnt;
    logic signed [47:0] rd_sum;

    logic             top_error_sticky;

    integer i;

    assign req_row    = read_req_payload[ROW_W-1:0];
    assign req_engine = read_req_payload[ROW_W +: ENG_W];

    assign load_id_valid   = (load_engine_id < NUM_ENGINES);
    assign load_target_idle = load_id_valid ? (~eng_busy[load_engine_id]) : 1'b0;

    assign load_ready = (~rst) & load_id_valid & load_target_idle;
    assign load_fire  = load_valid & load_ready;

    assign cmd_ready = ~rst;
    assign cmd_fire  = cmd_valid & cmd_ready;

    assign req_engine_valid = (req_engine < NUM_ENGINES);
    assign read_req_ready   = (~rst) & (~rd_pending) & req_engine_valid & eng_read_req_ready[req_engine];
    assign req_fire         = read_req_valid & read_req_ready;

    assign busy_vec = eng_busy;
    assign done_vec = eng_done;

    always_comb begin
        for (int e = 0; e < NUM_ENGINES; e++) begin
            eng_load_valid[e]    = load_fire & (load_engine_id == e[ENG_W-1:0]);
            eng_read_req_valid[e]= 1'b0;
        end
        if (req_fire) begin
            eng_read_req_valid[req_engine] = 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            eng_start_pulse <= '0;
            rd_pending      <= 1'b0;
            rd_wait_engine  <= 1'b0;
            rd_engine       <= '0;
            rd_row          <= '0;
            rd_delay_cnt    <= '0;
            rd_sum          <= '0;
            resp_valid      <= 1'b0;
            resp_payload    <= '0;
            top_error_sticky<= 1'b0;
        end else begin
            eng_start_pulse <= '0;

            if (load_valid && (!load_id_valid || !load_target_idle)) begin
                top_error_sticky <= 1'b1;
            end

            if (cmd_fire) begin
                if (cmd_payload == '0) begin
                    top_error_sticky <= 1'b1;
                end
                for (i = 0; i < NUM_ENGINES; i++) begin
                    if (cmd_payload[i]) begin
                        if (!eng_busy[i]) begin
                            eng_start_pulse[i] <= 1'b1;
                        end else begin
                            top_error_sticky <= 1'b1;
                        end
                    end
                end
            end

            if (|eng_err) begin
                top_error_sticky <= 1'b1;
            end

            if (req_fire) begin
                rd_pending     <= 1'b1;
                rd_wait_engine <= 1'b1;
                rd_engine      <= req_engine;
                rd_row         <= req_row;
                rd_delay_cnt   <= '0;
            end

            if (rd_wait_engine && eng_read_resp_valid[rd_engine]) begin
                rd_sum         <= eng_read_resp_data[rd_engine];
                rd_wait_engine <= 1'b0;
                if (READ_RESP_LATENCY == 1) begin
                    resp_valid            <= 1'b1;
                    resp_payload          <= '0;
                    resp_payload[47:0]    <= rd_sum;
                    resp_payload[54:48]   <= rd_row;
                    resp_payload[55]      <= rd_engine[0];
                end else begin
                    rd_delay_cnt <= READ_RESP_LATENCY - 1;
                end
            end else if (rd_pending && !rd_wait_engine && !resp_valid && (rd_delay_cnt != 0)) begin
                rd_delay_cnt <= rd_delay_cnt - 1'b1;
                if (rd_delay_cnt == 1) begin
                    resp_valid            <= 1'b1;
                    resp_payload          <= '0;
                    resp_payload[47:0]    <= rd_sum;
                    resp_payload[54:48]   <= rd_row;
                    resp_payload[55]      <= rd_engine[0];
                end
            end

            if (resp_valid && resp_ready) begin
                resp_valid   <= 1'b0;
                rd_pending   <= 1'b0;
            end
        end
    end

    assign error_sticky = top_error_sticky;

    genvar g;
    generate
        for (g = 0; g < NUM_ENGINES; g++) begin : gen_engines
            gemv_projection_engine #(
                .ROWS(ROWS),
                .LANES(LANES),
                .K(K),
                .K_WORDS(K_WORDS),
                .ACC_WIDTH(ACC_WIDTH),
                .COMPUTE_PIPE_STAGES(COMPUTE_PIPE_STAGES),
                .LOAD_DATA_WIDTH(LOAD_DATA_WIDTH)
            ) u_engine (
                .clk(clk),
                .rst(rst),
                .start(eng_start_pulse[g]),
                .load_valid(eng_load_valid[g]),
                .load_operand_sel(load_operand_sel),
                .load_group_idx(load_group_idx),
                .load_addr(load_addr),
                .load_data(load_data),
                .read_req_valid(eng_read_req_valid[g]),
                .read_req_row(req_row),
                .read_req_ready(eng_read_req_ready[g]),
                .read_resp_valid(eng_read_resp_valid[g]),
                .read_resp_data(eng_read_resp_data[g]),
                .busy(eng_busy[g]),
                .done(eng_done[g]),
                .error_illegal_cmd(eng_err[g])
            );
        end
    endgenerate

endmodule
