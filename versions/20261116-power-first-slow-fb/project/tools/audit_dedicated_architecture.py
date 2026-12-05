"""Gate the FPGA source set: numerical/constant memories are allowed, ISA is not."""
from pathlib import Path
import hashlib
import json
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
files = [ROOT / x.attrib['path'] for x in ET.parse(ROOT/'fusion.gprj').getroot().iter('File')
         if x.attrib.get('enable') == '1' and x.attrib['path'].endswith(('.v', '.sv'))]
forbidden = [r'\bssvep_engine\b', r'\bssvep_program_rom\b', r'\brom_instruction\b',
             r'\bopcode\b', r'\bstack\s*\[', r'\bpc\b', r'\br\s*\[\s*0\s*:\s*15\s*\]', r'assets/program\.hex']
hashes = {}
for p in files:
    text = p.read_text(encoding='utf-8')
    text = re.sub(r'/\*.*?\*/|//[^\n]*', '', text, flags=re.S)
    for pattern in forbidden:
        assert not re.search(pattern, text), f'Instruction architecture found: {p.name}: {pattern}'
    hashes[p.relative_to(ROOT).as_posix()] = hashlib.sha256(p.read_bytes()).hexdigest()
assert not (ROOT/'assets/program.hex').exists()
assert 'ssvep_hardware_core engine(' in (ROOT/'src/ssvep_live_kernel.sv').read_text()
operators = ['ssvep_batch_sos', 'ssvep_vector_mac', 'ssvep_matrix_mac', 'ssvep_jacobi']
core = (ROOT/'src/ssvep_hardware_core.sv').read_text()
assert all(name in core for name in operators)
result = dict(passed=True, instruction_rom=False, instruction_decoder=False,
              general_purpose_register_file=False, program_counter=False, call_stack=False,
              dedicated_operators=operators, source_sha256=hashes,
              note='Source-set gate; synthesized hierarchy is checked separately after synthesis. debug_pc ABI carries hardware phase only.')
(ROOT/'build').mkdir(exist_ok=True)
(ROOT/'build/architecture_audit.json').write_text(json.dumps(result, indent=2))
print('DEDICATED ARCHITECTURE PASS: no instruction ROM, decoder, GP register file, PC or call stack')
