"""Six bit-exact FBCCA windows from 625 decoded four-channel samples."""
import json
from integer_reference import Interpreter, fixture
from generate_microcode import ROOT

samples = fixture(0, 625)
vm = Interpreter()
results = vm.run(samples, method=0)
assert not vm.faults and len(results) == 6, vm.faults
assert [r['index'] for r in results] == [311, 374, 436, 499, 561, 624]
out = ROOT / 'sim/fixtures'
(out / 'continuous_625.input.txt').write_text(''.join(' '.join(map(str, row)) + '\n' for row in samples))
(out / 'continuous_625.expected.txt').write_text(''.join(
    ' '.join(map(str, [r['index'], r['mask'], r['epoch'], *r['scores_q']])) + '\n' for r in results))
(out / 'continuous_625.oracle.json').write_text(json.dumps(dict(samples=625, method='FBCCA', results=results), indent=2))
print('CONTINUOUS FIXTURE PASS: 625 samples, six exact FBCCA windows')
