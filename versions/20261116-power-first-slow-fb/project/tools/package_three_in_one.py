"""Package only the bitstream that passed build and matching RTL simulation."""
from hashlib import sha256
import argparse
import json
from pathlib import Path
import shutil

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--build', type=Path, default=root/'build/gowin')
build = parser.parse_args().build.resolve()
sim = root / 'build' / 'sim'
status = json.loads((build/'status.json').read_text())
validation = json.loads((sim/'status.json').read_text())
tests = {t['test'] for t in validation['tests'] if t['passed']}
required = {'tb_divider_exact', 'tb_compute', 'tb_panel_fix', 'tb_uart_recovery', 'tb_attention_welch', 'tb_continuous_links', 'tb_shared_uart', 'tb_continuous_eeg', 'tb_page_router', 'tb_startup_handshake', 'tb_status_cdc', 'tb_dac_pair'}
if not status['accepted'] or any(status['timing_violated_endpoints'].values()):
    raise SystemExit('Build did not pass timing')
if not validation['passed'] or not required <= tests:
    raise SystemExit('Required simulation results are missing')
for name, digest in status['source_sha256'].items():
    if sha256((root/name).read_bytes()).hexdigest() != digest:
        raise SystemExit(f'Build inputs changed: {name}')
for name, digest in validation['source_sha256'].items():
    if sha256((root/name).read_bytes()).hexdigest() != digest:
        raise SystemExit(f'Simulation inputs changed: {name}')
    if name in status['source_sha256'] and status['source_sha256'][name] != digest:
        raise SystemExit(f'Build and simulation used different inputs: {name}')

pnr = build/'impl'/'pnr'
bit = pnr/'fusion_single_board.fs'
digest = sha256(bit.read_bytes()).hexdigest()
if digest != status['bitstream_sha256']:
    raise SystemExit('Bitstream SHA256 mismatch')
delivery = root.parent/'delivery'
delivery.mkdir(exist_ok=True)
filename = 'three_in_one_power_first_slow_fb.fs'
shutil.copyfile(bit, delivery/filename)
assert sha256((delivery/filename).read_bytes()).hexdigest() == digest
(delivery/'SHA256.txt').write_text(f'{digest}  {filename}\n')
for source, name in (
    (build/'status.json', 'build_status.json'),
    (build/'synthesis.html', 'synthesis.html'),
    (build/'pnr.log', 'pnr.log'),
    (sim/'status.json', 'simulation_status.json'),
    (sim/'tb_attention_welch.log', 'attention_simulation.log'),
    (sim/'tb_panel_fix.log', 'panel_fix_simulation.log'),
    (sim/'tb_continuous_links.log', 'motion_dac_simulation.log'),
    (pnr/'fusion_single_board.tr', 'timing.tr'),
    (pnr/'fusion_single_board.rpt.txt', 'resources.txt'),
):
    shutil.copyfile(source, delivery/name)
print(delivery/filename)
print(digest)



