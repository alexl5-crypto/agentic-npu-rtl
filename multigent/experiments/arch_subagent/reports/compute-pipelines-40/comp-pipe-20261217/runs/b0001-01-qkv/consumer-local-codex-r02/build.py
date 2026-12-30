from pathlib import Path
import re, json
w=Path(__file__).resolve().parent
src=Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs/b0001-01-qkv/consumer-local-codex-r01')
s=(src/'rtl/qkv_gemm_engine.sv').read_text()
s=s.replace('logic next_pe_active, next_pe_clear;', 'logic next_pe_clear;')
s=s.replace('    logic active_tiles [TILE_ROWS][TILE_COLS];\n','')
s=s.replace('    assign next_pe_active = start_wave || (busy && !last_wave);\n','')
s=s[:s.index('    // Replicate')] + """    // Keep the forwarding enable compatible across tile boundaries.
    // Only the sum receives a per-group, registered one-cycle clear.
    for (genvar r = 0; r < TILE_ROWS; r++) begin : g_control_row
        for (genvar c = 0; c < TILE_COLS; c++) begin : g_control_tile
            (* equivalent_register_removal = "no" *) logic tile_clear;
            always_ff @(posedge clk) tile_clear <= !rst && next_pe_clear;
            assign clear_tiles[r][c] = tile_clear;
        end
    end

""" + s[s.index('    assign illegal_read'):]
s=s.replace('active_tiles[r / ROWS_PER_TILE][c / COLS_PER_TILE]', 'busy')
s=s[:s.index('    // Only the selected')] + """    // The leaf takes an unconditional snapshot. Only the upper
    // coordinates, captured for later merges, depend on admission.
    assign local_read_row = {(read_req_valid ? read_row[4:2] : 3'b0),read_row[1:0]};
    assign local_read_col = {(read_req_valid ? read_col[5:2] : 4'b0),read_col[1:0]};

""" + s[s.index('    // Sample legality'):]
assert 'active_tiles' not in s and 'DONT_TOUCH' not in s
(w/'rtl/qkv_gemm_engine.sv').write_text(s)
s=(src/'qkv_gate.py').read_text()
s=s.replace("RUN.parent / 'engine-slrs' / 'physical' / 'rtl'","Path('/home/alex/Documents/ppa-guidance-study-20261201/comp-pipe-20261215/runs/b0001-01-qkv/fixed-source/physical/rtl')")
s=s.replace('required by parent floorplan','for engine identity')
(w/'qkv_gate.py').write_text(s)
(w/'experiment.json').write_text(json.dumps(dict(case='b0001-01-qkv',arm=w.name,author='Codex local',placement='automatic',comparison_arm=str(src),testbench='tb_qkv',components=['cp_systolic_skew','cp_indexed_readout','cp_credit_sink'],changes=['shared per-engine step','local clear','unconditional low coordinate bits']),indent=2)+'\n')
