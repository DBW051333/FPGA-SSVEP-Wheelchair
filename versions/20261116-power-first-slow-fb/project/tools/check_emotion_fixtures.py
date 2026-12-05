"""Check existing model fixtures and UART goldens against the integer model.

The UART stimulus truncates uV to ADC counts before RTL converts back to Q8.
This tool changes neither weights nor model code.
"""
from pathlib import Path
import hashlib
import json
from emotion_integer_reference import infer, read_hex

ROOT = Path(__file__).resolve().parents[1]


def signed32(path):
    values = [int(v, 16) for v in path.read_text().split()]
    return [v - (1 << 32) if v >= 1 << 31 else v for v in values]


def main():
    weights = read_hex(ROOT / 'assets/emotion_demo.hex')
    seven = [int(v, 16) for v in (ROOT / 'assets/emotion_demo_7bit.hex').read_text().split()]
    assert weights == [v - 128 if v >= 64 else v for v in seven]
    existing = read_hex(ROOT / 'sim/fixtures/emotion_expected.hex')
    for case in range(6):
        flat = signed32(ROOT / f'sim/fixtures/emotion_input_{case}.hex')
        label, logits = infer([flat[i:i + 8] for i in range(0, 1000, 8)], weights)
        assert [label, *logits] == existing[case * 4:case * 4 + 4]
    values = signed32(ROOT / 'sim/mixed.hex')
    raw = []
    for t in range(500):
        row = []
        for q8 in values[t * 4:t * 4 + 4]:
            # Exactly the operation sequence in tb_shared_uart.packet.
            adc = int(q8 / 256.0 * 8388607.0 / 187500.0)
            row.append((adc * 96000011 + 8388608) >> 24)
        raw.append(row + [0] * 4)
    golden = []
    for window in range(4):
        label, logits = infer(raw[window * 125:(window + 1) * 125], weights)
        golden.extend([label, *logits])
    assert golden == read_hex(ROOT / 'sim/emotion_uart_expected.hex'), 'UART golden is stale'
    print('EMOTION FIXTURE PASS: six independent integer-model vectors and four UART windows; weights unchanged')


if __name__ == '__main__':
    main()
