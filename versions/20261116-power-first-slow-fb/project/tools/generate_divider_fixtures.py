from pathlib import Path
import math
import random

ROOT = Path(__file__).resolve().parents[1]
rng = random.Random(20261103)
cases = []


def wrap(v, bits):
    return v & ((1 << bits) - 1)


def add(op, a, b=0, wide=0):
    error = False
    if op == 2:
        error = a < 0
        result = 0 if error else math.isqrt(a << 28)
    elif b == 0:
        error = True
        result = 0
    else:
        n = a << 28 if op == 1 else wide
        result = abs(n) // abs(b)
        if (n < 0) != (b < 0):
            result = -result
        error = result < -(1 << 63) or result >= 1 << 63
    cases.append((op, a, b, wide, result, int(error)))


for a in (0, 1, -1, (1 << 63)-1, -(1 << 63), 268435456, -268435456):
    for b in (0, 1, -1, 2, -2, 250, (1 << 63)-1, -(1 << 63)):
        add(1, a, b)
for i in range(300):
    add(1, rng.randrange(-(1 << 63), 1 << 63), rng.choice([1, -1, rng.randrange(-(1 << 63), 1 << 63)]))
for n in (0, 1, -1, (1 << 127)-1, -(1 << 127), 1 << 64):
    for b in (0, 1, -1, 2, -2, 250, (1 << 63)-1, -(1 << 63)):
        add(4, 0, b, n)
for i in range(300):
    add(4, 0, rng.randrange(-(1 << 63), 1 << 63), rng.randrange(-(1 << 127), 1 << 127))
for a in (0, 1, -1, (1 << 63)-1, -(1 << 63)):
    add(2, a)
for i in range(100):
    add(2, rng.randrange(0, 1 << 63))
text = str(len(cases))+'\n'
for op, a, b, wide, result, error in cases:
    text += f'{op} {wrap(a,64):016x} {wrap(b,64):016x} {wrap(wide,128):032x} {wrap(result,64):016x} {error}\n'
(ROOT/'sim/fixtures/divider_exact.txt').write_text(text)
print('Independent Python integer fixtures:', len(cases))
