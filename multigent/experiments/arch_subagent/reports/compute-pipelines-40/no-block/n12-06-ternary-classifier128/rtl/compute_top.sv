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

    localparam int unsigned OUT_INDEX_WIDTH   = 8;
    localparam int unsigned LAST_STAGE        = LOOKUP_PIPE_STAGES - 1;
    localparam int unsigned RULE_INDEX_WIDTH  = (RULE_COUNT <= 1) ? 1 : $clog2(RULE_COUNT);

    // Two-level priority network parameters
    localparam int unsigned GROUP_SIZE        = 8;
    localparam int unsigned GROUP_COUNT       = (RULE_COUNT + GROUP_SIZE - 1) / GROUP_SIZE;
    localparam int unsigned GROUP_INDEX_WIDTH = (GROUP_COUNT <= 1) ? 1 : $clog2(GROUP_COUNT);
    localparam int unsigned LOCAL_INDEX_WIDTH = (GROUP_SIZE <= 1) ? 1 : $clog2(GROUP_SIZE);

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

    // Match/select helper signals
    logic [RULE_COUNT-1:0]                           rule_match_bits;
    logic [GROUP_COUNT-1:0]                          group_hit;
    logic [LOCAL_INDEX_WIDTH-1:0]                    group_local_index [0:GROUP_COUNT-1];
    logic [ACTION_WIDTH-1:0]                         group_action      [0:GROUP_COUNT-1];
    logic [GROUP_INDEX_WIDTH-1:0]                    winning_group;
    logic [LOCAL_INDEX_WIDTH-1:0]                    winning_local_index;
    logic [RULE_INDEX_WIDTH-1:0]                     winning_rule_index;

    logic pipe_empty;
    logic out_stall;
    logic advance_pipe;
    logic cfg_priority_block;

    logic cfg_fire;
    logic in_fire;

    integer i;
    integer s;
    integer g;
    integer j;
    integer ridx;

    // Output channel wiring from final pipeline stage
    assign out_valid  = (!rst) && pipe_valid[LAST_STAGE];
    assign out_hit    = pipe_hit[LAST_STAGE];
    assign out_index  = pipe_index[LAST_STAGE];
    assign out_action = pipe_action[LAST_STAGE];
    assign out_tag    = pipe_tag[LAST_STAGE];

    // Handshake/control
    assign pipe_empty         = (pipe_valid == '0);
    assign out_stall          = pipe_valid[LAST_STAGE] && (!out_ready);
    assign advance_pipe       = !out_stall;

    assign cfg_ready          = (!rst) && pipe_empty;
    assign cfg_priority_block = cfg_valid && cfg_ready;
    assign in_ready           = (!rst) && advance_pipe && (!cfg_priority_block);

    assign cfg_fire           = cfg_valid && cfg_ready;
    assign in_fire            = in_valid && in_ready;

    // Parallel ternary match + two-level lowest-index select
    always_comb begin
        // Stage A: full parallel match predicate generation
        for (i = 0; i < RULE_COUNT; i = i + 1) begin
            rule_match_bits[i] = rule_enable_store[i] &&
                                 ((in_key & rule_mask_store[i]) == (rule_key_store[i] & rule_mask_store[i]));
        end

        // Stage B: local winners per 8-rule group
        for (g = 0; g < GROUP_COUNT; g = g + 1) begin
            group_hit[g]         = 1'b0;
            group_local_index[g] = '0;
            group_action[g]      = '0;
            for (j = 0; j < GROUP_SIZE; j = j + 1) begin
                ridx = (g * GROUP_SIZE) + j;
                if ((ridx < RULE_COUNT) && (!group_hit[g]) && rule_match_bits[ridx]) begin
                    group_hit[g]         = 1'b1;
                    group_local_index[g] = j[LOCAL_INDEX_WIDTH-1:0];
                    group_action[g]      = rule_action_store[ridx];
                end
            end
        end

        // Stage C: global lowest-group winner select
        lookup_hit_comb    = 1'b0;
        winning_group      = '0;
        winning_local_index= '0;
        lookup_action_comb = '0;

        for (g = 0; g < GROUP_COUNT; g = g + 1) begin
            if ((!lookup_hit_comb) && group_hit[g]) begin
                lookup_hit_comb     = 1'b1;
                winning_group       = g[GROUP_INDEX_WIDTH-1:0];
                winning_local_index = group_local_index[g];
                lookup_action_comb  = group_action[g];
            end
        end

        if (lookup_hit_comb) begin
            winning_rule_index = (winning_group * GROUP_SIZE) + winning_local_index;
            lookup_index_comb  = {{(OUT_INDEX_WIDTH-RULE_INDEX_WIDTH){1'b0}}, winning_rule_index};
        end else begin
            winning_rule_index = '0;
            lookup_index_comb  = 8'hFF;
            lookup_action_comb = '0;
        end
    end

    // Sequential state updates
    always_ff @(posedge clk) begin
        if (rst) begin
            pipe_valid         <= '0;
            rule_enable_store  <= '0;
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
