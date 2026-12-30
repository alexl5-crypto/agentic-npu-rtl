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
    // One reservation follows every lookup through the pipeline and FIFO.
    wire capacity, accept, retire, write_cfg;
    logic [4:0] live;
    assign cfg_ready=!rst && (live==0);
    assign write_cfg=cfg_valid && cfg_ready;
    assign in_ready=capacity && !cfg_valid;
    assign accept=in_ready && in_valid;
    assign retire=out_valid && out_ready;
    always_ff @(posedge clk) begin
        if(rst) live<='0;
        else case ({accept,retire})
            2'b10: live<=live+1'b1;
            2'b01: live<=live-1'b1;
            default: ;
        endcase
    end

    // Each command and packet has a local registered copy per eight rules.
    // A config accepted one clock before a packet commits as that packet
    // enters the key distribution registers. Its compare sees the new rule.
    localparam int GROUPS=16, CONF_W=152;
    wire [GROUPS*64-1:0] keys;
    wire [GROUPS*CONF_W-1:0] commands;
    wire [GROUPS-1:0] write_group,key_valid;
    cp_operand_broadcast #(.WORD_W(64),.GROUPS(GROUPS)) key_copies (
        .clk,.rst,.in_valid(accept),.in_word(in_key),
        .group_valid(key_valid),.group_words(keys));
    cp_operand_broadcast #(.WORD_W(CONF_W),.GROUPS(GROUPS)) cfg_copies (
        .clk,.rst,.in_valid(write_cfg),
        .in_word({cfg_index,cfg_key,cfg_mask,cfg_action,cfg_enable}),
        .group_valid(write_group),.group_words(commands));

    wire [127:0] hit_bits;
    wire [128*16-1:0] actions;
    for(genvar g=0;g<GROUPS;g++) begin : bank
        wire [6:0] idx;
        wire [63:0] ck, cm;
        wire [15:0] ca;
        wire ce;
        assign {idx,ck,cm,ca,ce}=commands[g*CONF_W+:CONF_W];
        for(genvar j=0;j<8;j++) begin : entry
            localparam int POS=g*8+j;
            wire wr=write_group[g] && (idx==7'(POS));
            logic [63:0] key, mask;
            logic [15:0] action;
            logic enabled,match_q;
            logic [7:0] partial;
            always_ff @(posedge clk) begin
                if(rst) enabled<=1'b0;
                else if(wr) enabled<=ce;
                if(wr) begin
                    key<=ck;
                    mask<=cm;
                    action<=ca;
                end
                match_q<=enabled && (&partial);
            end
            for(genvar b=0;b<8;b++) begin : octet
                always_ff @(posedge clk)
                    partial[b]<=~|((keys[g*64+b*8+:8]^key[b*8+:8]) & mask[b*8+:8]);
            end
            assign hit_bits[POS]=match_q;
            assign actions[POS*16+:16]=action;
        end
    end
    logic v1,v2;
    logic [15:0] tag0,tag1,tag2;
    always_ff @(posedge clk) begin
        tag0<=in_tag;
        tag1<=tag0;
        tag2<=tag1;
        v1<=!rst && key_valid[0];
        v2<=!rst && v1;
    end
    wire winner_valid, winner_hit;
    wire [6:0] winner;
    wire [15:0] action,tag;
    cp_p2_first_match_tree #(.LANES(128),.DATA_W(16),.TAG_W(16)) tree (
        .clk,.rst,.in_valid(v2),.hits(hit_bits),.data_flat(actions),.in_tag(tag2),
        .out_valid(winner_valid),.out_hit(winner_hit),.out_index(winner),
        .out_data(action),.out_tag(tag));
    wire [40:0] response;
    cp_credit_sink #(.DATA_W(41),.DEPTH(16)) result_queue (
        .clk,.rst,.reserve_valid(in_valid && !cfg_valid),.reserve_ready(capacity),
        .result_valid(winner_valid),
        .result_data({tag,winner_hit,winner_hit?{1'b0,winner}:8'hff,winner_hit?action:16'd0}),
        .out_valid,.out_ready,.out_data(response));
    assign {out_tag,out_hit,out_index,out_action}=response;
endmodule
