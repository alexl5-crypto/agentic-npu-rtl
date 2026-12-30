"""Prepare a diagnostic RTL variant changing only the skew network valid timing."""
from pathlib import Path
out=Path('delayed')
out.mkdir(exist_ok=True)
for p in Path('archive').glob('*.sv'):
    txt=p.read_text()
    if p.name=='stereo_gemm_engine.sv':
        assert txt.count(' <= issue_read ? ')==2
        txt=txt.replace('  assign pe_valid = busy;', '''  assign pe_valid = busy;
  logic read_data_valid;
  always_ff @(posedge clk) read_data_valid <= !rst && issue_read;''')
        txt=txt.replace(' <= issue_read ? ',' <= read_data_valid ? ')
    (out/p.name).write_text(txt)
