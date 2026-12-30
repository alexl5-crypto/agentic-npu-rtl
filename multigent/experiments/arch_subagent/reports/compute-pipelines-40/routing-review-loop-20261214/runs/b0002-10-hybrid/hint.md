# Hybrid follow-up after a real registered readout still failed routing

Start from the latest reviewed hybrid r4, not the original selector. This is an
explicitly labeled combined physical repair, not a clean selector-only ablation.
The existing 4x4/4-row leaf and registered binary trees already exist and survive
placement. Do not repeat the previous patch or leave the GEMV memory unchanged.

Physical evidence: U280 xcu280-fsvh2892-2L-e, 4ns, Vivado2023.2, 4096DSP total.
GEMM0 owns 99% of resident cells in the worst placed level7 long-wire congestion
window. Other GEMM0 windows reach98-100%DSP occupancy. Its 96 logical4x4 tiles
have median source span39 DSP Y site indices across an88-index engine;41 tiles
span at least half the engine height. Logical squares did not become physical
locality. Metadata registers/SRLs also crossed out of the producing engine's SLR.
Do not claim GEMV explains all congestion; address GEMM locality as well.

Required memory change: GEMV has38184 LUTRAM LUTs and zero BRAM despite block
attributes. Six load-address bits drive~43246pins each. A native one-row probe
with the SAME K1024 and8products/row/cycle recovered 4BRAM tiles, zero LUTRAM,
298LUT versus1021LUT/592LUTRAM by wrapping the vector and row-weight memories in
a canonical synchronous RAM leaf with keep_hierarchy=yes on each instance.
The reference bank source and complete positive-probe engine are supplied below.
Generate the newly declared gemv_operand_bank module yourself in its own file.
Instantiate one per weight row and one for x; preserve all original bounds,
row/operand write qualification, enabled read behavior and read-during-write
semantics. No new external interface, memory read cycle, start delay, load beat
delay, address-generator behavior or arithmetic change. Preserve logical storage
contents/depth/width and one bank per concurrent row. Do not reset the RAM arrays.
Keep gemv_reduce8 byte-identical. A ram_style declaration alone is not a fix.

Required GEMM change: reorganize readout around column/row-stripe locality that
fits the existing systolic forwarding graph, with real registered small gathers
followed by bounded registered merges. A plausible option is per-column small
contiguous row stripes, merging stripes along the column in stages, then merging
neighbor columns. Avoid simultaneous collection across four physically separated
DSP columns at the first stage. Do not create a full-row/full-array snapshot or
a central all-candidates mux. Do not add an accumulator output copy per PE.
Preserve all MAC parallelism, compute scheduling, memories, forwarding and PE
reset/clear. gemm_pe must remain byte-identical. Preserve snapshot edge semantics
for accepted reads, including starts concurrent with a read. No added request
register may let a newer compute job overwrite the value before it is captured.
Register valid and selection metadata with the data; prevent intended local
relay registers from becoming one cross-engine SRL chain. Use temporary payload
without global stall/reset enables where its valid masks it. Final response must
still hold under backpressure. Physical hierarchy/replication hints are allowed
where justified, but do not invent fixed LOCs or RELATIVE grids.

Preserve top-level command encoding, one outstanding transaction, consecutive
GEMV pair snapshots, first-read done/error qualification, signed49-bit pair math,
64-bit response layout, invalid-request handling, restart and reset cancellation.
Keep the latest corrected top unchanged unless variable readout wait integration
requires a small proven change. Added result response cycles are already allowed;
initiation/compute cadence and external load semantics are not relaxed.

Emit complete changed files only. Explain exact old/new data and control stages,
why each first gather is narrower in physical producer scope, metadata alignment,
RAM mapping expectation, snapshot edges and module changes. All claims about
routing and equivalence remain hypotheses until tools check them. FULL regression
is required by the schema; the experiment performs only lint and focused checks
and will explicitly record that a full arithmetic regression was not run.

{
  "version": "physical-followup-v1",
  "model_calls": 0,
  "issues": [
    {
      "rule": "REQUESTED_BRAM_FELL_BACK_TO_LUTRAM",
      "warning_examples": [
        "WARNING: [Synth 8-6849] Infeasible attribute ram_style = \"block\" set for RAM \"b0002_10_hybrid_top/G_W_ROW[82].w_mem_reg\",trying to implement using LUTRAM",
        "WARNING: [Synth 8-6849] Infeasible attribute ram_style = \"block\" set for RAM \"b0002_10_hybrid_top/G_W_ROW[82].w_mem_reg\",trying to implement using LUTRAM",
        "WARNING: [Synth 8-6849] Infeasible attribute ram_style = \"block\" set for RAM \"b0002_10_hybrid_top/G_W_ROW[82].w_mem_reg\",trying to implement using LUTRAM",
        "WARNING: [Synth 8-6849] Infeasible attribute ram_style = \"block\" set for RAM \"b0002_10_hybrid_top/G_W_ROW[82].w_mem_reg\",trying to implement using LUTRAM"
      ],
      "hierarchy_evidence": [
        {
          "instance": "b0002_10_hybrid_top",
          "lutram_luts": 38184,
          "ramb36": "0",
          "ramb18": "160"
        },
        {
          "instance": "u_gemv_engine",
          "lutram_luts": 38184,
          "ramb36": "0",
          "ramb18": "0"
        },
        {
          "instance": "(u_gemv_engine)",
          "lutram_luts": 38184,
          "ramb36": "0",
          "ramb18": "0"
        }
      ],
      "hint": "Locate the named memories and qualify supported ports, clock, enable, depth and collision semantics. Extract a synchronous RAM bank with preserved hierarchy if supported. Confirm actual BRAM primitives before claiming a fix; a ram_style attribute alone is insufficient."
    },
    {
      "rule": "BROAD_NONCLOCK_COMMAND_DISTRIBUTION",
      "nets": [
        {
          "net": "load_cmd_payload[17]",
          "sink_pins": 43254,
          "driver_type": "PORT"
        },
        {
          "net": "load_cmd_payload[12]",
          "sink_pins": 43246,
          "driver_type": "PORT"
        },
        {
          "net": "load_cmd_payload[13]",
          "sink_pins": 43246,
          "driver_type": "PORT"
        },
        {
          "net": "load_cmd_payload[14]",
          "sink_pins": 43246,
          "driver_type": "PORT"
        },
        {
          "net": "load_cmd_payload[15]",
          "sink_pins": 43246,
          "driver_type": "PORT"
        },
        {
          "net": "load_cmd_payload[16]",
          "sink_pins": 43246,
          "driver_type": "PORT"
        }
      ],
      "hint": "Trace each net to its RTL source and consumers. Reduce memory implementation fanout first where applicable. Preserve truly local register copies if control remains broad; preserve data/address/valid alignment and the accumulator snapshot edge. Do not add metadata latency without proving producer lifetime."
    },
    {
      "rule": "LOGICAL_READOUT_TILES_NOT_PHYSICALLY_LOCAL",
      "engines": [
        {
          "engine": "0",
          "engine_bbox": [
            3,
            29,
            2,
            89
          ],
          "dsp_count": 1536,
          "tile_count": 96,
          "median_dsp_x_span": 6.0,
          "median_dsp_y_span": 39.0,
          "half_width_or_more_tiles": 0,
          "half_height_or_more_tiles": 41
        }
      ],
      "hint": "A bounded selector tree survived but its source tiles are scattered. Preserve the systolic forwarding topology and use column-oriented registered collection or explicit compatible hierarchy/locality guidance. Avoid full-result snapshots, global final muxes and speculative whole-array remapping. Check placed producer/register locality on the new exact netlist."
    }
  ],
  "status": "TRIGGERED",
  "missing_evidence": [],
  "inputs": {
    "synthesis_log": {
      "path": "/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-refinement-20261208/runs/b0002-10-hybrid/r4/physical/vivado.log",
      "sha256": "9a6237cce02ecaa68fa079b4d976bfbaf69e2cdcfb9c6ce7c5a28a06449c5a01"
    },
    "hierarchy": {
      "path": "/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-refinement-20261208/runs/b0002-10-hybrid/r4/physical/pre_route_hierarchy.rpt",
      "sha256": "a389da51cec6b6deb4f1816fed75166866cbcdbcb8a2e45be68beb3aaf2f9090"
    },
    "fanout": {
      "path": "/mnt/storage/alex/ppa-guidance-study-20261201/accum-readout-refinement-20261208/runs/b0002-10-hybrid/r4/physical/pre_route_high_fanout.rpt",
      "sha256": "dc247755e52c7e60fcf2a6f00bf90ddb381ac08c3e29ba6f8e934a666dda05d0"
    },
    "geometry": {
      "path": "/mnt/storage/alex/ppa-guidance-study-20261201/ffn-hybrid-analysis-20261209/hybrid-placed/tile-locality.json",
      "sha256": "2672039af0ab2880cc62fae48ed451c615134d042262a62df5c23db71e981560"
    }
  },
  "scope": "Experimental report-assisted follow-up; no automatic graph hook or routing guarantee"
}

The exact routed reference below preserves top-level response logic and reached 338 BRAM tiles with all 4096 DSPs. Preserve that memory architecture and registered source-local gathers. The read response waits already exist.

The reference below legally routed at the unchanged clock. Reproduce its bounded readout architecture and source semantics faithfully in your generated result. Do not invent structural changes solely to make the output different. Return complete changed module source.

ROUTED REFERENCE gemm_engine.sv
module gemm_engine #(
    parameter int GEMM_ROWS = 32,
    parameter int GEMM_COLS = 48,
    parameter int GEMM_K = 96,
    parameter int GEMM_BANKS = 1,
    parameter int K_MAX_SUPPORTED = 2048
) (
    input  logic clk,
    input  logic rst,
    input  logic load_valid,
    input  logic load_operand_sel,
    input  logic [((GEMM_BANKS>1)?$clog2(GEMM_BANKS):1)-1:0] load_bank_sel,
    input  logic [6:0] load_group_idx,
    input  logic [($clog2(K_MAX_SUPPORTED)>0?$clog2(K_MAX_SUPPORTED):1)-1:0] load_addr_k,
    input  logic [511:0] load_data_word,
    input  logic start_pulse,
    input  logic [((GEMM_BANKS>1)?$clog2(GEMM_BANKS):1)-1:0] start_bank_sel,
    input  logic clear_accum,
    input  logic read_req_valid,
    input  logic [($clog2(GEMM_ROWS)>0?$clog2(GEMM_ROWS):1)-1:0] read_row_idx,
    input  logic [($clog2(GEMM_COLS)>0?$clog2(GEMM_COLS):1)-1:0] read_col_idx,
    output logic signed [47:0] read_data_s48,
    output logic read_data_valid,
    output logic busy,
    output logic done_pulse,
    output logic error_sticky
);
    localparam int BANK_W = (GEMM_BANKS > 1) ? $clog2(GEMM_BANKS) : 1;
    localparam int K_W = (GEMM_K > 1) ? $clog2(GEMM_K+1) : 1;
    localparam int TOTAL_CYCLES = GEMM_K + GEMM_ROWS + GEMM_COLS + 8;
    localparam int TOTAL_W = (TOTAL_CYCLES > 1) ? $clog2(TOTAL_CYCLES+1) : 1;

    localparam int ROW_W = (GEMM_ROWS > 1) ? $clog2(GEMM_ROWS) : 1;
    localparam int COL_W = (GEMM_COLS > 1) ? $clog2(GEMM_COLS) : 1;

    localparam int ROW_STRIPE = 4;
    localparam int ROW_STRIPES = (GEMM_ROWS + ROW_STRIPE - 1) / ROW_STRIPE;
    localparam int ROW_STRIPE_W = (ROW_STRIPES > 1) ? $clog2(ROW_STRIPES) : 1;
    localparam int ROW_MERGE_LEVELS = (ROW_STRIPES > 1) ? $clog2(ROW_STRIPES) : 0;
    localparam int COL_MERGE_LEVELS = (GEMM_COLS > 1) ? $clog2(GEMM_COLS) : 0;
    localparam int READ_PIPE_STAGES = 1 + ROW_MERGE_LEVELS + COL_MERGE_LEVELS;
    localparam int ROW_STAGE_DIM = (ROW_MERGE_LEVELS > 0) ? ROW_MERGE_LEVELS : 1;
    localparam int COL_STAGE_DIM = (COL_MERGE_LEVELS > 0) ? COL_MERGE_LEVELS : 1;

    logic [BANK_W-1:0] active_bank;
    logic [K_W-1:0] k_count;
    logic [TOTAL_W-1:0] total_count;
    logic inject_valid_d1;
    logic clear_accum_pulse;

    logic signed [15:0] a_rd_data [0:GEMM_BANKS-1][0:GEMM_ROWS-1];
    logic signed [15:0] b_rd_data [0:GEMM_BANKS-1][0:GEMM_COLS-1];

    logic signed [15:0] a_in_raw [0:GEMM_ROWS-1];
    logic signed [15:0] b_in_raw [0:GEMM_COLS-1];
    logic signed [15:0] a_skew [0:GEMM_ROWS-1];
    logic signed [15:0] b_skew [0:GEMM_COLS-1];
    logic a_skew_v [0:GEMM_ROWS-1];
    logic b_skew_v [0:GEMM_COLS-1];

    logic signed [15:0] a_bus [0:GEMM_ROWS-1][0:GEMM_COLS];
    logic signed [15:0] b_bus [0:GEMM_ROWS][0:GEMM_COLS-1];
    logic v_a [0:GEMM_ROWS-1][0:GEMM_COLS];
    logic v_b [0:GEMM_ROWS][0:GEMM_COLS-1];

    logic signed [47:0] pe_accum [0:GEMM_ROWS-1][0:GEMM_COLS-1];

    (* shreg_extract = "no" *) logic [READ_PIPE_STAGES-1:0] read_valid_pipe;
    (* shreg_extract = "no" *) logic [ROW_STRIPE_W-1:0] read_row_stripe_pipe [0:READ_PIPE_STAGES-1];
    (* shreg_extract = "no" *) logic [COL_W-1:0] read_col_pipe [0:READ_PIPE_STAGES-1];

    logic signed [47:0] leaf_stage_data [0:ROW_STRIPES-1][0:GEMM_COLS-1];
    logic signed [47:0] row_stage_data [0:ROW_STAGE_DIM-1][0:ROW_STRIPES-1][0:GEMM_COLS-1];
    logic signed [47:0] row_selected_col [0:GEMM_COLS-1];
    logic signed [47:0] col_stage_data [0:COL_STAGE_DIM-1][0:GEMM_COLS-1];
    logic signed [47:0] read_tree_final;

    wire compute_rd_en = busy && (k_count < GEMM_K);

    genvar gb, gr, gc;
    generate
        for (gb = 0; gb < GEMM_BANKS; gb++) begin : G_A_BANK
            for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_A_ROW
                (* ram_style = "block" *) logic signed [15:0] a_mem [0:GEMM_K-1];
                localparam int ROW_GROUP = gr / 32;
                localparam int ROW_LANE  = gr % 32;
                always_ff @(posedge clk) begin
                    if (load_valid && (load_operand_sel == 1'b0) && (load_bank_sel == gb[BANK_W-1:0]) && (load_addr_k < GEMM_K) && (load_group_idx == ROW_GROUP[6:0])) begin
                        a_mem[load_addr_k] <= load_data_word[(ROW_LANE*16) +: 16];
                    end
                    if (compute_rd_en && (active_bank == gb[BANK_W-1:0]) && (k_count < GEMM_K)) begin
                        a_rd_data[gb][gr] <= a_mem[k_count];
                    end
                end
            end
        end

        for (gb = 0; gb < GEMM_BANKS; gb++) begin : G_B_BANK
            for (gc = 0; gc < GEMM_COLS; gc++) begin : G_B_COL
                (* ram_style = "block" *) logic signed [15:0] b_mem [0:GEMM_K-1];
                localparam int COL_GROUP = gc / 32;
                localparam int COL_LANE  = gc % 32;
                always_ff @(posedge clk) begin
                    if (load_valid && (load_operand_sel == 1'b1) && (load_bank_sel == gb[BANK_W-1:0]) && (load_addr_k < GEMM_K) && (load_group_idx == COL_GROUP[6:0])) begin
                        b_mem[load_addr_k] <= load_data_word[(COL_LANE*16) +: 16];
                    end
                    if (compute_rd_en && (active_bank == gb[BANK_W-1:0]) && (k_count < GEMM_K)) begin
                        b_rd_data[gb][gc] <= b_mem[k_count];
                    end
                end
            end
        end
    endgenerate

    integer i;
    always_comb begin
        for (i = 0; i < GEMM_ROWS; i++) a_in_raw[i] = a_rd_data[active_bank][i];
        for (i = 0; i < GEMM_COLS; i++) b_in_raw[i] = b_rd_data[active_bank][i];
    end

    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_A_SKEW
            if (gr == 0) begin
                assign a_skew[gr] = a_in_raw[gr];
                assign a_skew_v[gr] = inject_valid_d1;
            end else begin : G_A_S
                logic signed [15:0] sh_data [0:gr-1];
                logic sh_valid [0:gr-1];
                integer sd;
                always_ff @(posedge clk) begin
                    sh_data[0] <= a_in_raw[gr];
                    sh_valid[0] <= inject_valid_d1;
                    for (sd = 1; sd < gr; sd++) begin
                        sh_data[sd] <= sh_data[sd-1];
                        sh_valid[sd] <= sh_valid[sd-1];
                    end
                end
                assign a_skew[gr] = sh_data[gr-1];
                assign a_skew_v[gr] = sh_valid[gr-1];
            end
        end

        for (gc = 0; gc < GEMM_COLS; gc++) begin : G_B_SKEW
            if (gc == 0) begin
                assign b_skew[gc] = b_in_raw[gc];
                assign b_skew_v[gc] = inject_valid_d1;
            end else begin : G_B_S
                logic signed [15:0] sh_data [0:gc-1];
                logic sh_valid [0:gc-1];
                integer sd;
                always_ff @(posedge clk) begin
                    sh_data[0] <= b_in_raw[gc];
                    sh_valid[0] <= inject_valid_d1;
                    for (sd = 1; sd < gc; sd++) begin
                        sh_data[sd] <= sh_data[sd-1];
                        sh_valid[sd] <= sh_valid[sd-1];
                    end
                end
                assign b_skew[gc] = sh_data[gc-1];
                assign b_skew_v[gc] = sh_valid[gc-1];
            end
        end
    endgenerate

    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_BOUND_R
            assign a_bus[gr][0] = a_skew[gr];
            assign v_a[gr][0]   = a_skew_v[gr];
        end
        for (gc = 0; gc < GEMM_COLS; gc++) begin : G_BOUND_C
            assign b_bus[0][gc] = b_skew[gc];
            assign v_b[0][gc]   = b_skew_v[gc];
        end
    endgenerate

    generate
        for (gr = 0; gr < GEMM_ROWS; gr++) begin : G_PE_ROW
            for (gc = 0; gc < GEMM_COLS; gc++) begin : G_PE_COL
                logic pe_out_valid;
                gemm_pe u_pe (
                    .clk(clk),
                    .rst(rst),
                    .in_a(a_bus[gr][gc]),
                    .in_b(b_bus[gr][gc]),
                    .in_valid(v_a[gr][gc] & v_b[gr][gc]),
                    .clear_accum(clear_accum_pulse),
                    .out_a(a_bus[gr][gc+1]),
                    .out_b(b_bus[gr+1][gc]),
                    .out_valid(pe_out_valid),
                    .accum_out(pe_accum[gr][gc])
                );
                assign v_a[gr][gc+1] = pe_out_valid;
                assign v_b[gr+1][gc] = pe_out_valid;
            end
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done_pulse <= 1'b0;
            error_sticky <= 1'b0;
            active_bank <= '0;
            k_count <= '0;
            total_count <= '0;
            inject_valid_d1 <= 1'b0;
            clear_accum_pulse <= 1'b0;
        end else begin
            done_pulse <= 1'b0;
            clear_accum_pulse <= 1'b0;

            if (load_valid && busy) error_sticky <= 1'b1;

            if (start_pulse) begin
                if (busy) begin
                    error_sticky <= 1'b1;
                end else begin
                    busy <= 1'b1;
                    active_bank <= (GEMM_BANKS > 1) ? start_bank_sel : '0;
                    k_count <= '0;
                    total_count <= '0;
                    inject_valid_d1 <= 1'b0;
                    clear_accum_pulse <= clear_accum;
                end
            end else if (busy) begin
                total_count <= total_count + 1'b1;
                if (k_count < GEMM_K) k_count <= k_count + 1'b1;
                inject_valid_d1 <= compute_rd_en;

                if (total_count == TOTAL_CYCLES-1) begin
                    busy <= 1'b0;
                    done_pulse <= 1'b1;
                end
            end else begin
                inject_valid_d1 <= 1'b0;
            end
        end
    end

    integer rv;
    always_ff @(posedge clk) begin
        if (rst) begin
            read_valid_pipe <= '0;
        end else begin
            read_valid_pipe[0] <= read_req_valid;
            read_row_stripe_pipe[0] <= (read_row_idx >> 2);
            read_col_pipe[0] <= read_col_idx;
            for (rv = 1; rv < READ_PIPE_STAGES; rv++) begin
                read_valid_pipe[rv] <= read_valid_pipe[rv-1];
                read_row_stripe_pipe[rv] <= read_row_stripe_pipe[rv-1];
                read_col_pipe[rv] <= read_col_pipe[rv-1];
            end
        end
    end

    genvar rc, rs, lr, rl, rn, cl, cn;
    generate
        for (rc = 0; rc < GEMM_COLS; rc++) begin : G_READ_COL
            for (rs = 0; rs < ROW_STRIPES; rs++) begin : G_READ_STRIPE
                localparam int R_BASE = rs * ROW_STRIPE;
                logic signed [47:0] cand [0:3];

                for (lr = 0; lr < 4; lr++) begin : G_CAND
                    localparam int R_IDX = R_BASE + lr;
                    if (R_IDX < GEMM_ROWS) begin : G_CAND_V
                        assign cand[lr] = pe_accum[R_IDX][rc];
                    end else begin : G_CAND_Z
                        assign cand[lr] = '0;
                    end
                end

                always_ff @(posedge clk) begin
                    logic [1:0] off;
                    logic signed [47:0] sel;
                    sel = '0;
                    if ((read_row_idx >= R_BASE) && (read_row_idx < (R_BASE + ROW_STRIPE))) begin
                        off = read_row_idx - R_BASE;
                        case (off)
                            2'd0: sel = cand[0];
                            2'd1: sel = cand[1];
                            2'd2: sel = cand[2];
                            2'd3: sel = cand[3];
                            default: sel = '0;
                        endcase
                    end
                    leaf_stage_data[rs][rc] <= sel;
                end
            end

            for (rl = 0; rl < ROW_MERGE_LEVELS; rl++) begin : G_ROW_MERGE_LEVEL
                localparam int PREV_N = (ROW_STRIPES + (1 << rl) - 1) / (1 << rl);
                localparam int NEXT_N = (PREV_N + 1) / 2;
                localparam int SPAN = (1 << rl);
                for (rn = 0; rn < NEXT_N; rn++) begin : G_ROW_MERGE_NODE
                    localparam int LEFT_IDX = 2*rn;
                    localparam int RIGHT_IDX = 2*rn + 1;
                    localparam bit RIGHT_EXISTS = (RIGHT_IDX < PREV_N);
                    localparam int RIGHT_BASE = (2*rn + 1) * SPAN;
                    if (rl == 0) begin : G_ROW_FROM_LEAF
                        always_ff @(posedge clk) begin
                            if (RIGHT_EXISTS && (read_row_stripe_pipe[rl] >= RIGHT_BASE)) begin
                                row_stage_data[rl][rn][rc] <= leaf_stage_data[RIGHT_IDX][rc];
                            end else begin
                                row_stage_data[rl][rn][rc] <= leaf_stage_data[LEFT_IDX][rc];
                            end
                        end
                    end else begin : G_ROW_FROM_ROW
                        always_ff @(posedge clk) begin
                            if (RIGHT_EXISTS && (read_row_stripe_pipe[rl] >= RIGHT_BASE)) begin
                                row_stage_data[rl][rn][rc] <= row_stage_data[rl-1][RIGHT_IDX][rc];
                            end else begin
                                row_stage_data[rl][rn][rc] <= row_stage_data[rl-1][LEFT_IDX][rc];
                            end
                        end
                    end
                end
            end

            if (ROW_MERGE_LEVELS > 0) begin : G_ROW_SEL_M
                assign row_selected_col[rc] = row_stage_data[ROW_MERGE_LEVELS-1][0][rc];
            end else begin : G_ROW_SEL_L
                assign row_selected_col[rc] = leaf_stage_data[0][rc];
            end
        end

        for (cl = 0; cl < COL_MERGE_LEVELS; cl++) begin : G_COL_MERGE_LEVEL
            localparam int PREV_N = (GEMM_COLS + (1 << cl) - 1) / (1 << cl);
            localparam int NEXT_N = (PREV_N + 1) / 2;
            localparam int SPAN = (1 << cl);
            for (cn = 0; cn < NEXT_N; cn++) begin : G_COL_MERGE_NODE
                localparam int LEFT_IDX = 2*cn;
                localparam int RIGHT_IDX = 2*cn + 1;
                localparam bit RIGHT_EXISTS = (RIGHT_IDX < PREV_N);
                localparam int RIGHT_BASE = (2*cn + 1) * SPAN;
                if (cl == 0) begin : G_COL_FROM_ROW
                    always_ff @(posedge clk) begin
                        if (RIGHT_EXISTS && (read_col_pipe[ROW_MERGE_LEVELS + cl] >= RIGHT_BASE)) begin
                            col_stage_data[cl][cn] <= row_selected_col[RIGHT_IDX];
                        end else begin
                            col_stage_data[cl][cn] <= row_selected_col[LEFT_IDX];
                        end
                    end
                end else begin : G_COL_FROM_COL
                    always_ff @(posedge clk) begin
                        if (RIGHT_EXISTS && (read_col_pipe[ROW_MERGE_LEVELS + cl] >= RIGHT_BASE)) begin
                            col_stage_data[cl][cn] <= col_stage_data[cl-1][RIGHT_IDX];
                        end else begin
                            col_stage_data[cl][cn] <= col_stage_data[cl-1][LEFT_IDX];
                        end
                    end
                end
            end
        end
    endgenerate

    generate
        if (COL_MERGE_LEVELS > 0) begin : G_READ_FINAL_M
            assign read_tree_final = col_stage_data[COL_MERGE_LEVELS-1][0];
        end else begin : G_READ_FINAL_L
            assign read_tree_final = row_selected_col[0];
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            read_data_valid <= 1'b0;
            read_data_s48 <= '0;
        end else begin
            read_data_valid <= read_valid_pipe[READ_PIPE_STAGES-1];
            read_data_s48 <= read_tree_final;
        end
    end

endmodule

ROUTED REFERENCE gemv_engine.sv
module gemv_engine #(
    parameter int GEMV_ROWS = 128,
    parameter int GEMV_LANES = 8,
    parameter int GEMV_K = 1024,
    parameter int K_MAX_SUPPORTED = 2048
) (
    input  logic clk,
    input  logic rst,
    input  logic load_valid,
    input  logic load_operand_sel,
    input  logic [($clog2(GEMV_ROWS)>0?$clog2(GEMV_ROWS):1)-1:0] load_row_idx,
    input  logic [($clog2(K_MAX_SUPPORTED/GEMV_LANES)>0?$clog2(K_MAX_SUPPORTED/GEMV_LANES):1)-1:0] load_addr_step,
    input  logic [511:0] load_data_word,
    input  logic start_pulse,
    input  logic clear_accum,
    input  logic read_req_valid,
    input  logic [($clog2(GEMV_ROWS)>0?$clog2(GEMV_ROWS):1)-1:0] read_row_idx,
    output logic signed [47:0] read_data_s48,
    output logic read_data_valid,
    output logic busy,
    output logic done_pulse,
    output logic error_sticky
);
    localparam int K_GROUPS = GEMV_K / GEMV_LANES;
    localparam int STEP_W = (K_GROUPS > 1) ? $clog2(K_GROUPS+1) : 1;
    localparam int TOTAL_CYCLES = K_GROUPS + 8;
    localparam int TOTAL_W = (TOTAL_CYCLES > 1) ? $clog2(TOTAL_CYCLES+1) : 1;
    localparam int ROW_W = (GEMV_ROWS > 1) ? $clog2(GEMV_ROWS) : 1;
    localparam int ADDR_W = ((K_MAX_SUPPORTED/GEMV_LANES) > 1) ? $clog2(K_MAX_SUPPORTED/GEMV_LANES) : 1;
    localparam int WORD_W = 16*GEMV_LANES;

    localparam int GROUP_SZ = 4;
    localparam int ROW_GROUPS = (GEMV_ROWS + GROUP_SZ - 1) / GROUP_SZ;
    localparam int GROUP_W = (ROW_GROUPS > 1) ? $clog2(ROW_GROUPS) : 1;
    localparam int MERGE_LEVELS = (ROW_GROUPS > 1) ? $clog2(ROW_GROUPS) : 0;
    localparam int READ_PIPE_STAGES = 1 + MERGE_LEVELS;
    localparam int MERGE_STAGE_DIM = (MERGE_LEVELS > 0) ? MERGE_LEVELS : 1;

    logic [STEP_W-1:0] step_count;
    logic [TOTAL_W-1:0] total_count;
    logic [ADDR_W-1:0] rd_addr_step;
    logic reduce_in_valid;

    logic [WORD_W-1:0] x_rd_word;
    logic [WORD_W-1:0] w_rd_word [0:GEMV_ROWS-1];

    logic signed [47:0] accum [0:GEMV_ROWS-1];

    logic sum_valid [0:GEMV_ROWS-1];
    logic signed [34:0] sum_out [0:GEMV_ROWS-1];

    logic [READ_PIPE_STAGES-1:0] read_valid_pipe;
    logic [GROUP_W-1:0] read_group_pipe [0:READ_PIPE_STAGES-1];
    logic signed [47:0] leaf_stage_data [0:ROW_GROUPS-1];
    logic signed [47:0] merge_stage_data [0:MERGE_STAGE_DIM-1][0:ROW_GROUPS-1];
    logic signed [47:0] read_tree_final;

    wire compute_rd_en = busy && (step_count < K_GROUPS);

    wire x_we = load_valid && load_operand_sel && (load_addr_step < K_GROUPS);
    wire x_re = compute_rd_en && (rd_addr_step < K_GROUPS);

    (* keep_hierarchy = "yes" *) gemv_operand_bank #(
        .W(WORD_W),
        .D(K_GROUPS),
        .A(ADDR_W)
    ) u_x_bank (
        .clk(clk),
        .we(x_we),
        .re(x_re),
        .wa(load_addr_step),
        .ra(rd_addr_step),
        .di(load_data_word[WORD_W-1:0]),
        .q(x_rd_word)
    );

    genvar r;
    generate
        for (r = 0; r < GEMV_ROWS; r++) begin : G_W_ROW
            wire w_we = load_valid && !load_operand_sel && (load_row_idx == r[ROW_W-1:0]) && (load_addr_step < K_GROUPS);
            wire w_re = compute_rd_en && (rd_addr_step < K_GROUPS);

            (* keep_hierarchy = "yes" *) gemv_operand_bank #(
                .W(WORD_W),
                .D(K_GROUPS),
                .A(ADDR_W)
            ) u_w_bank (
                .clk(clk),
                .we(w_we),
                .re(w_re),
                .wa(load_addr_step),
                .ra(rd_addr_step),
                .di(load_data_word[WORD_W-1:0]),
                .q(w_rd_word[r])
            );

            logic signed [31:0] p0,p1,p2,p3,p4,p5,p6,p7;
            always_comb begin
                p0 = $signed(w_rd_word[r][ 15:  0]) * $signed(x_rd_word[ 15:  0]);
                p1 = $signed(w_rd_word[r][ 31: 16]) * $signed(x_rd_word[ 31: 16]);
                p2 = $signed(w_rd_word[r][ 47: 32]) * $signed(x_rd_word[ 47: 32]);
                p3 = $signed(w_rd_word[r][ 63: 48]) * $signed(x_rd_word[ 63: 48]);
                p4 = $signed(w_rd_word[r][ 79: 64]) * $signed(x_rd_word[ 79: 64]);
                p5 = $signed(w_rd_word[r][ 95: 80]) * $signed(x_rd_word[ 95: 80]);
                p6 = $signed(w_rd_word[r][111: 96]) * $signed(x_rd_word[111: 96]);
                p7 = $signed(w_rd_word[r][127:112]) * $signed(x_rd_word[127:112]);
            end

            gemv_reduce8 u_reduce8 (
                .clk(clk),
                .in_valid(reduce_in_valid),
                .prod0(p0), .prod1(p1), .prod2(p2), .prod3(p3),
                .prod4(p4), .prod5(p5), .prod6(p6), .prod7(p7),
                .sum_valid(sum_valid[r]),
                .sum_out(sum_out[r])
            );

            always_ff @(posedge clk) begin
                if (rst) begin
                    accum[r] <= '0;
                end else begin
                    if (start_pulse && !busy && clear_accum) accum[r] <= '0;
                    else if (sum_valid[r]) accum[r] <= accum[r] + {{13{sum_out[r][34]}}, sum_out[r]};
                end
            end
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done_pulse <= 1'b0;
            error_sticky <= 1'b0;
            step_count <= '0;
            total_count <= '0;
            rd_addr_step <= '0;
            reduce_in_valid <= 1'b0;
        end else begin
            done_pulse <= 1'b0;

            if (load_valid && busy) error_sticky <= 1'b1;

            if (start_pulse) begin
                if (busy) begin
                    error_sticky <= 1'b1;
                end else begin
                    busy <= 1'b1;
                    step_count <= '0;
                    total_count <= '0;
                    rd_addr_step <= '0;
                    reduce_in_valid <= 1'b0;
                end
            end else if (busy) begin
                total_count <= total_count + 1'b1;
                if (step_count < K_GROUPS) begin
                    rd_addr_step <= step_count[ADDR_W-1:0];
                    step_count <= step_count + 1'b1;
                    reduce_in_valid <= 1'b1;
                end else begin
                    reduce_in_valid <= 1'b0;
                end

                if (total_count == TOTAL_CYCLES-1) begin
                    busy <= 1'b0;
                    done_pulse <= 1'b1;
                    reduce_in_valid <= 1'b0;
                end
            end else begin
                reduce_in_valid <= 1'b0;
            end
        end
    end

    integer rv;
    always_ff @(posedge clk) begin
        if (rst) begin
            read_valid_pipe <= '0;
        end else begin
            read_valid_pipe[0] <= read_req_valid;
            read_group_pipe[0] <= (read_row_idx >> 2);
            for (rv = 1; rv < READ_PIPE_STAGES; rv++) begin
                read_valid_pipe[rv] <= read_valid_pipe[rv-1];
                read_group_pipe[rv] <= read_group_pipe[rv-1];
            end
        end
    end

    genvar g;
    generate
        for (g = 0; g < ROW_GROUPS; g++) begin : G_READ_LEAF
            localparam int BASE = g * GROUP_SZ;
            logic signed [47:0] cand [0:3];

            genvar lr;
            for (lr = 0; lr < 4; lr++) begin : G_CAND
                localparam int RIDX = BASE + lr;
                if (RIDX < GEMV_ROWS) begin : G_VALID
                    assign cand[lr] = accum[RIDX];
                end else begin : G_PAD
                    assign cand[lr] = '0;
                end
            end

            always_ff @(posedge clk) begin
                logic [1:0] off;
                logic signed [47:0] sel;
                sel = '0;
                if ((read_row_idx >= BASE) && (read_row_idx < (BASE + GROUP_SZ))) begin
                    off = read_row_idx - BASE;
                    case (off)
                        2'd0: sel = cand[0];
                        2'd1: sel = cand[1];
                        2'd2: sel = cand[2];
                        2'd3: sel = cand[3];
                        default: sel = '0;
                    endcase
                end
                leaf_stage_data[g] <= sel;
            end
        end
    endgenerate

    genvar ml, mn;
    generate
        for (ml = 0; ml < MERGE_LEVELS; ml++) begin : G_READ_MERGE_LEVEL
            localparam int PREV_N = (ROW_GROUPS + (1 << ml) - 1) / (1 << ml);
            localparam int NEXT_N = (PREV_N + 1) / 2;
            localparam int SPAN = (1 << ml);
            for (mn = 0; mn < NEXT_N; mn++) begin : G_READ_MERGE_NODE
                localparam int LEFT_IDX = 2*mn;
                localparam int RIGHT_IDX = 2*mn + 1;
                localparam bit RIGHT_EXISTS = (RIGHT_IDX < PREV_N);
                localparam int RIGHT_BASE = (2*mn + 1) * SPAN;
                if (ml == 0) begin : G_FROM_LEAF
                    always_ff @(posedge clk) begin
                        if (RIGHT_EXISTS && (read_group_pipe[ml] >= RIGHT_BASE)) begin
                            merge_stage_data[ml][mn] <= leaf_stage_data[RIGHT_IDX];
                        end else begin
                            merge_stage_data[ml][mn] <= leaf_stage_data[LEFT_IDX];
                        end
                    end
                end else begin : G_FROM_MERGE
                    always_ff @(posedge clk) begin
                        if (RIGHT_EXISTS && (read_group_pipe[ml] >= RIGHT_BASE)) begin
                            merge_stage_data[ml][mn] <= merge_stage_data[ml-1][RIGHT_IDX];
                        end else begin
                            merge_stage_data[ml][mn] <= merge_stage_data[ml-1][LEFT_IDX];
                        end
                    end
                end
            end
        end
    endgenerate

    generate
        if (MERGE_LEVELS > 0) begin : G_READ_FINAL_M
            assign read_tree_final = merge_stage_data[MERGE_LEVELS-1][0];
        end else begin : G_READ_FINAL_L
            assign read_tree_final = leaf_stage_data[0];
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            read_data_valid <= 1'b0;
            read_data_s48 <= '0;
        end else begin
            read_data_valid <= read_valid_pipe[READ_PIPE_STAGES-1];
            read_data_s48 <= read_tree_final;
        end
    end

endmodule

ROUTED REFERENCE gemv_operand_bank.sv
module gemv_operand_bank #(
    parameter int W = 128,
    parameter int D = 128,
    parameter int A = 8
) (
    input  logic         clk,
    input  logic         we,
    input  logic         re,
    input  logic [A-1:0] wa,
    input  logic [A-1:0] ra,
    input  logic [W-1:0] di,
    output logic [W-1:0] q
);
    (* ram_style = "block" *) logic [W-1:0] mem [0:D-1];

    always_ff @(posedge clk) begin
        if (we) mem[wa] <= di;
        if (re) q <= mem[ra];
    end
endmodule
