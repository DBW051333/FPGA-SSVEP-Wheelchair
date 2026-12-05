"""Check unique pad assignment, interface coverage and command defaults."""
from pathlib import Path
import re,json
ROOT=Path(__file__).resolve().parents[1]
def main():
 cst=(ROOT/'constraints/fusion.cst').read_text()
 pins=re.findall(r'IO_LOC\s+"([^"]+)"\s+(\w+);',cst)
 assert len(pins)==len({p for p,b in pins}),'duplicate port'
 assert len(pins)==len({b for p,b in pins}),'duplicate pad'
 top=(ROOT/'src/fusion_top.v').read_text().split(');',1)[0]
 # Ports use explicit input/output, optional wire and one packed dimension.
 ports=[]
 for m in re.finditer(r'\b(?:input|output)\s+(?:wire\s+)?(?:\[(\d+):(\d+)\]\s*)?([^;]+?)(?=,\s*(?:input|output)\b|$)',top):
  high,low,names=m.groups()
  for name in names.strip().rstrip(',').split(','):
   name=name.strip()
   if high is None:ports.append(name)
   else:ports.extend(f'{name}[{i}]' for i in range(int(low),int(high)+1))
 assert set(ports)=={p for p,b in pins},(set(ports)-{p for p,b in pins},{p for p,b in pins}-set(ports))
 expected={'receiver_rx':'A13','receiver_tx':'A14','mute_led':'C14','sos_led':'D15','dac_din':'P5','dac_sclk':'P4','dac_cs_n':'P2'}
 assert all(dict(pins)[p]==v for p,v in expected.items())
 motion=(ROOT/'src/motion_link.sv').read_text()
 panel=(ROOT/'src/panel_key_link.sv').read_text()
 assert 'PULSE_CYCLES=25000000' in panel
 full_top=(ROOT/'src/fusion_top.v').read_text()
 assert 'CONTINUOUS_MODE=1' in full_top and 'ACTION_CYCLES=150000000' in full_top
 assert 'KEY_CYCLES=25000000' in full_top
 assert "|{5'b0,s2_power}" in full_top
 assert '.CONTINUOUS_MODE(CONTINUOUS_MODE)' in full_top
 assert 'PULSE_CYCLES=150000000' in motion and 'HEARTBEAT_CYCLES=27000' in motion and 'WATCHDOG_CYCLES=500000' in motion
 (ROOT/'build').mkdir(exist_ok=True)
 (ROOT/'build/interface_check.json').write_text(json.dumps({'passed':True,'port_bits':len(ports),'pins':dict(pins)},indent=2))
 print('INTERFACE PASS:',len(ports),'unique top-level bits/pads; direction 3000 ms / function 500 ms; S2 power bit0')
if __name__=='__main__':main()
