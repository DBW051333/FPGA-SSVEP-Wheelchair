"""Try a different clock order and routing algorithm with the reviewed synthesis inputs and same SDC."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import build

root = build.ROOT
primary = root/'build/gowin'
status = json.loads((primary/'status.json').read_text())
if not status.get('synthesis_passed'):
    raise RuntimeError('Missing reviewed synthesis results')
snapshot = status['source_sha256']
stage = Path(tempfile.mkdtemp(prefix='fusion_place3_'))
for name, digest in snapshot.items():
    source = root/name
    if hashlib.sha256(source.read_bytes()).hexdigest() != digest:
        raise RuntimeError(f'Synthesis inputs changed: {name}')
    dest = stage/name
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, dest)
shutil.copytree(Path(status['stage'])/'impl/gwsynthesis', stage/'impl/gwsynthesis')
script = (stage/'build.tcl').read_text().replace('set_option -clock_route_order 1', 'set_option -clock_route_order 0').replace('set_option -route_option 0', 'set_option -route_option 2').replace('set_option -place_option 1', 'set_option -place_option 3')
(stage/'place3.tcl').write_text(script)
out = root/'build/gowin_place3'
out.mkdir(parents=True, exist_ok=True)
shutil.copyfile(primary/'synthesis.html', out/'synthesis.html')
tool = 'C:/Gowin/Gowin_V1.9.12.03_x64/IDE/bin/gw_sh.exe'
print('PLACE 3 / ROUTE 2', stage, flush=True)
with (out/'pnr.log').open('w') as log:
    run = subprocess.run([tool, 'place3.tcl'], cwd=stage, stdout=log,
                         stderr=subprocess.STDOUT, env=dict(os.environ, QIANSAI_GOWIN_PHASE='pnr'))
if run.returncode:
    raise RuntimeError('Alternate placement failed')
build.accept_build(stage, out, snapshot, tool)
result = json.loads((out/'status.json').read_text())
result['route_option'] = 2
result['place_option'] = 3
result['clock_route_order'] = 0
shutil.copyfile(stage/'place3.tcl', out/'place3.tcl')
(out/'status.json').write_text(json.dumps(result, indent=2))
