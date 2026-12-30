module compute_top #(
    parameter int RECORD_COUNT      = 32,
    parameter int KEY_WIDTH         = 16,
    parameter int PAYLOAD_WIDTH     = 16,
    parameter int TAG_WIDTH         = 16,
    parameter int LANE_INDEX_WIDTH  = 5,
    parameter int SORT_STAGE_COUNT  = 15,
    parameter int PIPELINE_DEPTH    = 16
) (
    input  logic                               clk,
    input  logic                               rst,
    input  logic                               in_valid,
    output logic                               in_ready,
    input  logic [RECORD_COUNT*KEY_WIDTH-1:0]  in_keys,
    input  logic [RECORD_COUNT*PAYLOAD_WIDTH-1:0] in_payloads,
    input  logic [TAG_WIDTH-1:0]               in_tag,
    output logic                               out_valid,
    input  logic                               out_ready,
    output logic [RECORD_COUNT*KEY_WIDTH-1:0]  out_keys,
    output logic [RECORD_COUNT*PAYLOAD_WIDTH-1:0] out_payloads,
    output logic [TAG_WIDTH-1:0]               out_tag
);

    localparam int LAST_STAGE = PIPELINE_DEPTH - 1;

    // Bitonic network schedule for 32 lanes: 15 layers.
    localparam int STAGE_K [0:SORT_STAGE_COUNT-1] = '{
        2, 4, 4, 8, 8, 8, 16, 16, 16, 16, 32, 32, 32, 32, 32
    };
    localparam int STAGE_J [0:SORT_STAGE_COUNT-1] = '{
        1, 2, 1, 4, 2, 1, 8, 4, 2, 1, 16, 8, 4, 2, 1
    };

    logic [KEY_WIDTH-1:0]        stage_keys     [0:PIPELINE_DEPTH-1][0:RECORD_COUNT-1];
    logic [PAYLOAD_WIDTH-1:0]    stage_payloads [0:PIPELINE_DEPTH-1][0:RECORD_COUNT-1];
    logic [LANE_INDEX_WIDTH-1:0] stage_idx      [0:PIPELINE_DEPTH-1][0:RECORD_COUNT-1];
    logic [TAG_WIDTH-1:0]        stage_tag      [0:PIPELINE_DEPTH-1];
    logic                        stage_valid    [0:PIPELINE_DEPTH-1];

    logic [KEY_WIDTH-1:0]        layer_keys     [0:SORT_STAGE_COUNT-1][0:RECORD_COUNT-1];
    logic [PAYLOAD_WIDTH-1:0]    layer_payloads [0:SORT_STAGE_COUNT-1][0:RECORD_COUNT-1];
    logic [LANE_INDEX_WIDTH-1:0] layer_idx      [0:SORT_STAGE_COUNT-1][0:RECORD_COUNT-1];

    logic can_advance;
    logic in_fire;
    logic stage_ce [0:PIPELINE_DEPTH-1];

    function automatic logic tuple_gt(
        input logic [KEY_WIDTH-1:0] key_a,
        input logic [LANE_INDEX_WIDTH-1:0] idx_a,
        input logic [KEY_WIDTH-1:0] key_b,
        input logic [LANE_INDEX_WIDTH-1:0] idx_b
    );
        tuple_gt = (key_a > key_b) || ((key_a == key_b) && (idx_a > idx_b));
    endfunction

    function automatic logic tuple_lt(
        input logic [KEY_WIDTH-1:0] key_a,
        input logic [LANE_INDEX_WIDTH-1:0] idx_a,
        input logic [KEY_WIDTH-1:0] key_b,
        input logic [LANE_INDEX_WIDTH-1:0] idx_b
    );
        tuple_lt = (key_a < key_b) || ((key_a == key_b) && (idx_a < idx_b));
    endfunction

    assign can_advance = (~stage_valid[LAST_STAGE]) || out_ready;
    assign in_ready    = can_advance && (~rst);
    assign in_fire     = in_valid && in_ready && (~rst);

    genvar ce_s;
    generate
        for (ce_s = 0; ce_s < PIPELINE_DEPTH; ce_s = ce_s + 1) begin : gen_stage_ce
            assign stage_ce[ce_s] = can_advance;
        end
    endgenerate

    genvar gs;
    generate
        for (gs = 0; gs < SORT_STAGE_COUNT; gs = gs + 1) begin : gen_sort_layers
            always_comb begin
                for (int i = 0; i < RECORD_COUNT; i = i + 1) begin
                    layer_keys[gs][i]     = stage_keys[gs][i];
                    layer_payloads[gs][i] = stage_payloads[gs][i];
                    layer_idx[gs][i]      = stage_idx[gs][i];
                end

                for (int i = 0; i < RECORD_COUNT; i = i + 1) begin
                    int ixj;
                    bit ascending;
                    ixj = i ^ STAGE_J[gs];
                    if (ixj > i) begin
                        ascending = ((i & STAGE_K[gs]) == 0);
                        if (ascending) begin
                            if (tuple_gt(stage_keys[gs][i], stage_idx[gs][i],
                                         stage_keys[gs][ixj], stage_idx[gs][ixj])) begin
                                layer_keys[gs][i]       = stage_keys[gs][ixj];
                                layer_payloads[gs][i]   = stage_payloads[gs][ixj];
                                layer_idx[gs][i]        = stage_idx[gs][ixj];
                                layer_keys[gs][ixj]     = stage_keys[gs][i];
                                layer_payloads[gs][ixj] = stage_payloads[gs][i];
                                layer_idx[gs][ixj]      = stage_idx[gs][i];
                            end
                        end else begin
                            if (tuple_lt(stage_keys[gs][i], stage_idx[gs][i],
                                         stage_keys[gs][ixj], stage_idx[gs][ixj])) begin
                                layer_keys[gs][i]       = stage_keys[gs][ixj];
                                layer_payloads[gs][i]   = stage_payloads[gs][ixj];
                                layer_idx[gs][i]        = stage_idx[gs][ixj];
                                layer_keys[gs][ixj]     = stage_keys[gs][i];
                                layer_payloads[gs][ixj] = stage_payloads[gs][i];
                                layer_idx[gs][ixj]      = stage_idx[gs][i];
                            end
                        end
                    end
                end
            end
        end
    endgenerate

    genvar s;
    generate
        for (s = 1; s < PIPELINE_DEPTH; s = s + 1) begin : gen_stage_regs
            always_ff @(posedge clk) begin
                if (rst) begin
                    stage_valid[s] <= 1'b0;
                end else if (stage_ce[s]) begin
                    stage_valid[s] <= stage_valid[s-1];
                    stage_tag[s]   <= stage_tag[s-1];
                    for (int i = 0; i < RECORD_COUNT; i = i + 1) begin
                        stage_keys[s][i]     <= layer_keys[s-1][i];
                        stage_payloads[s][i] <= layer_payloads[s-1][i];
                        stage_idx[s][i]      <= layer_idx[s-1][i];
                    end
                end
            end
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            stage_valid[0] <= 1'b0;
        end else if (stage_ce[0]) begin
            stage_valid[0] <= in_fire;
            if (in_fire) begin
                stage_tag[0] <= in_tag;
                for (int i = 0; i < RECORD_COUNT; i = i + 1) begin
                    stage_keys[0][i]     <= in_keys[i*KEY_WIDTH +: KEY_WIDTH];
                    stage_payloads[0][i] <= in_payloads[i*PAYLOAD_WIDTH +: PAYLOAD_WIDTH];
                    stage_idx[0][i]      <= LANE_INDEX_WIDTH'(i);
                end
            end
        end
    end

    assign out_valid = stage_valid[LAST_STAGE];
    assign out_tag   = stage_tag[LAST_STAGE];

    always_comb begin
        for (int i = 0; i < RECORD_COUNT; i = i + 1) begin
            out_keys[i*KEY_WIDTH +: KEY_WIDTH]             = stage_keys[LAST_STAGE][i];
            out_payloads[i*PAYLOAD_WIDTH +: PAYLOAD_WIDTH] = stage_payloads[LAST_STAGE][i];
        end
    end

endmodule
