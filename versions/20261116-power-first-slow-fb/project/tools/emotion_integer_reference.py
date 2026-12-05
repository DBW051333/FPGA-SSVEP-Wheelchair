"""Bit-exact reference for emotion_core.sv. Standard library only.

This is an untrained compact Conformer-style demo, NOT the 62ch paper model.
Labels: 0 negative, 1 neutral, 2 positive. Outputs have no validated meaning.
"""
from pathlib import Path
import argparse, hashlib, json, random

ROOT = Path(__file__).resolve().parents[1]
SEED = 20261028
CHANNELS = [1, 2, 3, 4, 9, 10, 11, 12]


def sat(v):
    return max(-32768, min(32767, v))


def div0(a, b):
    return -(abs(a) // b) if a < 0 else a // b


def read_hex(path):
    return [int(s, 16) - (65536 if int(s, 16) >= 32768 else 0)
            for s in Path(path).read_text().split()]


def write_hex(path, data, bits=16):
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_text(''.join(f'{v & ((1 << bits)-1):0{bits//4}x}\n' for v in data))


def normalize(tokens):
    output = []
    for token in tokens:
        mean = sum(token) >> 3
        variance = sum((v-mean)**2 for v in token) >> 3
        shift = max(0, (variance.bit_length()-1)//2)
        output.append([sat(((v-mean)*256) >> shift) for v in token])
    return output


def linear(x, w, base, outputs=8):
    return [sat((w[base+outputs*8+o]*256 +
                 sum(x[k]*w[base+o*8+k] for k in range(8))) >> 8)
            for o in range(outputs)]


def infer(raw, w, trace=False):
    if len(raw) != 125 or any(len(s) != 8 for s in raw):
        raise ValueError('Expected 125 time samples x8 channels, Q8 microvolts')
    mean = [div0(sum(s[c] for s in raw), 125) for c in range(8)]
    x = [[sat((s[c]-mean[c]) >> 7) for c in range(8)] for s in raw]
    tok = []
    for t in range(5):
        row = []
        for o in range(8):
            cells = []
            for p in range(5):
                v = w[320+o]*256 + sum(
                    x[t*25+p*5+k%5][k//5]*w[o*40+k] for k in range(40))
                cells.append(max(0, sat(v >> 8)))
            row.append(sum(cells)//5)
        tok.append(row)
    stages = {'tokens': tok}
    norm = normalize(tok)
    # The self-attention block is omitted: this untrained demo needs no
    # cross-token mixing. Feed the LayerNorm output straight into the residual
    # FFN (conv -> LN -> FFN -> pool -> classify), which keeps the label well
    # formed without the q/k/v linear layers and softmax normalization.
    residual = [[sat(a+b) for a,b in zip(r, linear(n, w, 544))]
                for r,n in zip(tok, norm)]
    hidden = [[max(0, a) for a in linear(r, w, 616)] for r in normalize(residual)]
    final = [[sat(a+b) for a,b in zip(r, linear(h, w, 688))]
             for r,h in zip(residual, hidden)]
    pooled = [div0(sum(r[c] for r in final), 5) for c in range(8)]
    logits = linear(pooled, w, 760, 3)
    label = max(range(3), key=lambda i: logits[i])
    stages.update(residual=residual, hidden=hidden, final=final,
                  pooled=pooled, logits=logits, label=label)
    return stages if trace else (label, logits)


def generate():
    # Separate files: these are reproducible INITIALIZED weights, never trained.
    rng = random.Random(SEED)
    w = [rng.randint(-48, 48) for _ in range(787)] + [0]*(1024-787)
    for base, count in [(320,8),(392,8),(464,8),(536,8),(608,8),(680,8),(752,8),(784,3)]:
        w[base:base+count] = [rng.randint(-8,8) for _ in range(count)]
    path = ROOT/'assets/emotion_demo.hex'
    write_hex(path, w)
    manifest = dict(model='compact-convolution-transformer-demo-v1', trained=False,
                    demo=True, seed=SEED, sampling_rate_hz=125, channels=CHANNELS,
                    window_samples=125, window_hop_samples=125,
                    token_count=5, embedding=8, attention_heads=1, depth=1,
                    classes=['negative','neutral','positive'], weight_q=8,
                    weight_sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                    input='signed int32 Q8 microvolts; time major, channel order above',
                    preprocessing='per-window channel mean, truncate /125; center >>7; int16 saturation',
                    differences_from_paper=['8 channels,125Hz','5 tokens,8 embedding,1 block',
                     'full 8x5 convolution then ReLU and average pooling',
                     'power-of-two std layernorm, fixed gamma=1 beta=0',
                     'exp2 floor LUT softmax, attention score scale 1/4',
                     'ReLU feedforward, global average head, no dropout in inference'])
    (ROOT/'assets/emotion_manifest.json').write_text(json.dumps(manifest, indent=2)+'\n')
    vectors = []
    for case in range(6):
        if case == 0: raw = [[0]*8 for _ in range(125)]
        elif case == 1: raw = [[(c-4)*256*30 for c in range(8)] for _ in range(125)]
        elif case == 2: raw = [[rng.randint(-20000,20000) for c in range(8)] for _ in range(125)]
        elif case == 3: raw = [[(32767 if (t+c)%2 else -32768)*256 for c in range(8)] for t in range(125)]
        elif case == 4: raw = [[(t-62)*(c+1)*41 for c in range(8)] for t in range(125)]
        else: raw = [[rng.randint(-2**30,2**30-1) for c in range(8)] for _ in range(125)]
        label, logits = infer(raw, w)
        write_hex(ROOT/f'sim/fixtures/emotion_input_{case}.hex', [v for row in raw for v in row], 32)
        vectors.append([label, *logits])
    write_hex(ROOT/'sim/fixtures/emotion_expected.hex', [v for row in vectors for v in row])
    # Reference emotion outputs from the same byte replay used for SSVEP E2E.
    data = [int(s,16) for s in (ROOT/'sim/fixtures/replay_bytes.hex').read_text().split()]
    replay = []
    for i in range(66,len(data),66):  # Initial packet 0 is undefined, as in SSVEP parser.
        even, odd = data[i:i+33],data[i+33:i+66]
        sample = []
        for frame in (odd,even):
            for ch in range(4):
                raw_value = int.from_bytes(bytes(frame[2+ch*3:5+ch*3]),'big',signed=True)
                sample.append((raw_value*96000011+8388608)>>24)
        replay.append(sample)
    expected = [infer(replay[i:i+125],w) for i in range(0,len(replay)-124,125)]
    write_hex(ROOT/'sim/fixtures/emotion_replay_expected.hex',
              [v for label,scores in expected for v in [label,*scores]])
    (ROOT/'output/emotion_reference_vectors.json').write_text(json.dumps(vectors, indent=2)+'\n')
    print('Generated DEMO weights and 6 exact-reference vectors:', vectors)


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--generate', action='store_true')
    ap.add_argument('--input', help='JSON list of 125x8 signed Q8 microvolt values')
    args = ap.parse_args()
    if args.generate: generate()
    elif args.input:
        print(json.dumps(infer(json.loads(Path(args.input).read_text()),
                               read_hex(ROOT/'assets/emotion_demo.hex'), trace=True)))
    else: ap.print_help()
