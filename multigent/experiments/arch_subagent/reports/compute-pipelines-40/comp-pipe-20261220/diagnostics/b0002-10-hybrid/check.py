from pathlib import Path
from multigent.comp_pipe import bench
import json, sys
base=Path(__file__).resolve().parent
w=base/sys.argv[1]
p=(base/'archive')
ref=bench.read(p/'manifest.json')
assert bench.digest(p/'manifest.json')==bench.read(p/'result.json')['manifest_sha256']
expected={file[4:]:sha for file,sha in ref['files'].items() if file.startswith('rtl/') and file.endswith('.sv')}
assert expected==bench.rtl_hashes(p/'rtl')
assert expected==bench.rtl_hashes(base.parents[1]/'controls'/'b0002-10-hybrid'/'rtl')
tb=bench.LIB/'tests/tb_p4_hybrid.sv'
(w/'input-hashes.json').write_text(json.dumps(dict(archived_manifest_sha256=bench.digest(p/'manifest.json'),archived_rtl=expected,candidate_rtl=bench.rtl_hashes(w/'rtl'),testbench=str(tb),testbench_sha256=bench.digest(tb)),indent=2)+'\n')
bench.check_simulation(w)
