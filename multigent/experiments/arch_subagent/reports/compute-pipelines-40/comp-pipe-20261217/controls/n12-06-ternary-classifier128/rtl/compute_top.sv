module compute_top #(
    parameter int unsigned RULE_COUNT         = 128,
    parameter int unsigned KEY_WIDTH          = 64,
    parameter int unsigned ACTION_WIDTH       = 16,
    parameter int unsigned TAG_WIDTH          = 16,
    parameter int unsigned LOOKUP_PIPE_STAGES = 3
) (
    input  logic                    clk,
    input  logic                    rst,

    input  logic                    cfg_valid,
    output logic                    cfg_ready,
    input  logic [6:0]              cfg_index,
    input  logic [KEY_WIDTH-1:0]    cfg_key,
    input  logic [KEY_WIDTH-1:0]    cfg_mask,
    input  logic [ACTION_WIDTH-1:0] cfg_action,
    input  logic                    cfg_enable,

    input  logic                    in_valid,
    output logic                    in_ready,
    input  logic [KEY_WIDTH-1:0]    in_key,
    input  logic [TAG_WIDTH-1:0]    in_tag,

    output logic                    out_valid,
    input  logic                    out_ready,
    output logic                    out_hit,
    output logic [7:0]              out_index,
    output logic [ACTION_WIDTH-1:0] out_action,
    output logic [TAG_WIDTH-1:0]    out_tag
);

    localparam int unsigned OUT_INDEX_WIDTH = 8;
    localparam int unsigned LAST_STAGE      = LOOKUP_PIPE_STAGES - 1;

    // Rule storage
    logic [KEY_WIDTH-1:0]    rule_key_store    [0:RULE_COUNT-1];
    logic [KEY_WIDTH-1:0]    rule_mask_store   [0:RULE_COUNT-1];
    logic [ACTION_WIDTH-1:0] rule_action_store [0:RULE_COUNT-1];
    logic [RULE_COUNT-1:0]   rule_enable_store;

    // Result pipeline
    logic [LOOKUP_PIPE_STAGES-1:0]        pipe_valid;
    logic [0:LOOKUP_PIPE_STAGES-1]        pipe_hit;
    logic [OUT_INDEX_WIDTH-1:0]           pipe_index  [0:LOOKUP_PIPE_STAGES-1];
    logic [ACTION_WIDTH-1:0]              pipe_action [0:LOOKUP_PIPE_STAGES-1];
    logic [TAG_WIDTH-1:0]                 pipe_tag    [0:LOOKUP_PIPE_STAGES-1];

    // Lookup combinational result (from current input + current rule tables)
    logic                            lookup_hit_comb;
    logic [OUT_INDEX_WIDTH-1:0]      lookup_index_comb;
    logic [ACTION_WIDTH-1:0]         lookup_action_comb;

    logic pipe_empty;
    logic out_stall;
    logic advance_pipe;
    logic cfg_priority_block;

    logic cfg_fire;
    logic in_fire;
    logic out_fire;

    integer i;
    integer s;

    // Output channel wiring from final pipeline stage
    assign out_valid  = (!rst) && pipe_valid[LAST_STAGE];
    assign out_hit    = pipe_hit[LAST_STAGE];
    assign out_index  = pipe_index[LAST_STAGE];
    assign out_action = pipe_action[LAST_STAGE];
    assign out_tag    = pipe_tag[LAST_STAGE];

    // Handshake/control
    assign pipe_empty          = (pipe_valid == '0);
    assign out_stall           = pipe_valid[LAST_STAGE] && (!out_ready);
    assign advance_pipe        = !out_stall;

    assign cfg_ready           = (!rst) && pipe_empty;
    assign cfg_priority_block  = cfg_valid && cfg_ready;
    assign in_ready            = (!rst) && advance_pipe && (!cfg_priority_block);

    assign cfg_fire            = cfg_valid && cfg_ready;
    assign in_fire             = in_valid && in_ready;
    assign out_fire            = out_valid && out_ready;

    // Parallel ternary match + lowest-index select
    always_comb begin
        logic found;
        found            = 1'b0;
        lookup_hit_comb  = 1'b0;
        lookup_index_comb = 8'hFF;
        lookup_action_comb = '0;

        for (i = 0; i < RULE_COUNT; i = i + 1) begin
            if (!found && rule_enable_store[i] &&
                ((in_key & rule_mask_store[i]) == (rule_key_store[i] & rule_mask_store[i]))) begin
                found             = 1'b1;
                lookup_hit_comb   = 1'b1;
                lookup_index_comb = i[OUT_INDEX_WIDTH-1:0];
                lookup_action_comb = rule_action_store[i];
            end
        end
    end

    // Sequential state updates
    always_ff @(posedge clk) begin
        if (rst) begin
            pipe_valid        <= '0;
            rule_enable_store <= '0;
        end else begin
            // Atomic rule overwrite on cfg accept
            if (cfg_fire) begin
                rule_key_store[cfg_index]    <= cfg_key;
                rule_mask_store[cfg_index]   <= cfg_mask;
                rule_action_store[cfg_index] <= cfg_action;
                rule_enable_store[cfg_index] <= cfg_enable;
            end

            // Stallable fixed-depth pipeline
            if (advance_pipe) begin
                for (s = LAST_STAGE; s > 0; s = s - 1) begin
                    pipe_valid[s]  <= pipe_valid[s-1];
                    pipe_hit[s]    <= pipe_hit[s-1];
                    pipe_index[s]  <= pipe_index[s-1];
                    pipe_action[s] <= pipe_action[s-1];
                    pipe_tag[s]    <= pipe_tag[s-1];
                end

                pipe_valid[0] <= in_fire;
                if (in_fire) begin
                    pipe_hit[0]    <= lookup_hit_comb;
                    pipe_index[0]  <= lookup_index_comb;
                    pipe_action[0] <= lookup_action_comb;
                    pipe_tag[0]    <= in_tag;
                end
            end
        end
    end

endmodule
