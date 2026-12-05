"""Retry implementation with unchanged RTL and a new place option.

Stages the prior netlist but lets Gowin regenerate synthesis if it requires it.
Never stages a previous physical result or bitstream.
"""
from pathlib import Path
import hashlib,json,shutil,subprocess,tempfile
import build

ROOT=build.ROOT
out=ROOT/'build/gowin'
old=json.loads((out/'status.json').read_text())
previous=Path(old['stage'])
for name,h in old['source_sha256'].items():
    if name!='build.tcl':
        assert hashlib.sha256((ROOT/name).read_bytes()).hexdigest()==h,'Synthesis input changed: '+name
failure=ROOT.parent/'validation/failed_place1'
failure.mkdir(parents=True,exist_ok=True)
for name in ('fusion_single_board.tr','fusion_single_board.rpt.txt'):
    shutil.copy2(previous/'impl/pnr'/name,failure/name)
shutil.copy2(out/'console.log',failure/'console.log')
stage=Path(tempfile.mkdtemp(prefix='fusion_pnr2_'))
snapshot={}
for folder in ('src','assets','constraints'):
    shutil.copytree(ROOT/folder,stage/folder)
    for f in (ROOT/folder).rglob('*'):
        if f.is_file():snapshot[f.relative_to(ROOT).as_posix()]=hashlib.sha256(f.read_bytes()).hexdigest()
for name in ('fusion.gprj','build.tcl'):
    shutil.copy2(ROOT/name,stage/name)
    snapshot[name]=hashlib.sha256((ROOT/name).read_bytes()).hexdigest()
shutil.copytree(previous/'impl/gwsynthesis',stage/'impl/gwsynthesis')
netlist=stage/'impl/gwsynthesis/fusion_single_board.vg'
netlist_hash=hashlib.sha256(netlist.read_bytes()).hexdigest()
script=(stage/'build.tcl').read_text().replace('run all','run pnr')
(stage/'retry_pnr.tcl').write_text(script)
(out/'status.json').write_text(json.dumps(dict(accepted=False,stage=str(stage),source_sha256=snapshot),indent=2))
print('PNR RETRY:',stage,flush=True)
tool=old['tool'] if 'tool'in old else 'C:/Gowin/Gowin_V1.9.12.03_x64/IDE/bin/gw_sh.exe'
with (out/'console.log').open('w') as log:
    result=subprocess.run([tool,'retry_pnr.tcl'],cwd=stage,stdout=log,stderr=subprocess.STDOUT)
if result.returncode:raise RuntimeError('PNR retry failed; inspect console.log')
build.accept_build(stage,out,snapshot,tool)
accepted=json.loads((out/'status.json').read_text())
regenerated='GowinSynthesis start' in (out/'console.log').read_text(errors='replace')
accepted.update(implementation_mode='Fresh synthesis and physical retry' if regenerated else 'PnR-only retry; unchanged synthesized RTL netlist',
                synthesis_source_stage=str(stage) if regenerated else str(previous),
                synthesis_netlist_sha256=hashlib.sha256(netlist.read_bytes()).hexdigest(),
                pnr_tcl_sha256=hashlib.sha256((stage/'retry_pnr.tcl').read_bytes()).hexdigest())
(out/'status.json').write_text(json.dumps(accepted,indent=2))
