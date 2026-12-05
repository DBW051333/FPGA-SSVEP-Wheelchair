"""Independent Python integer references for the new tensor and SOS kernels."""
from pathlib import Path
import random

ROOT=Path(__file__).resolve().parents[1]
rng=random.Random(20261103)
MASK64=(1<<64)-1


def signed(v,bits=64):
    v&=(1<<bits)-1
    return v-(1<<bits) if v>>(bits-1) else v


def hx(v):
    return f'{v&MASK64:016x}'


def checked(v):
    assert -(1<<63)<=v<(1<<63)
    return v


def mul(a,b):
    p=a*b
    v=(abs(p)+(1<<27))>>28
    return checked(-v if p<0 else v)


def sos(x,coeff,state):
    for sec in range(len(coeff)//5):
        b0,b1,b2,a1,a2=coeff[sec*5:sec*5+5]
        z1,z2=state[sec*2:sec*2+2]
        y=checked(mul(b0,x)+z1)
        state[sec*2]=checked(checked(mul(b1,x)-mul(a1,y))+z2)
        state[sec*2+1]=checked(mul(b2,x)-mul(a2,y))
        x=y
    return x


matrix_cases=[]
ident=[(1<<28) if i%5==0 else 0 for i in range(16)]
for t in (0,1):
    matrix_cases.append((t,ident,[rng.randrange(-(1<<36),1<<36) for _ in range(16)]))
for i in range(64):
    matrix_cases.append((i&1,[rng.randrange(-(1<<36),1<<36) for _ in range(16)],
                         [rng.randrange(-(1<<36),1<<36) for _ in range(16)]))
matrix_cases += [(0,[(1<<63)-1]*16,[(1<<63)-1]*16),
                 (1,[-(1<<63)]*16,[-(1<<63)]*16),
                 (0,[0]*16,[-(1<<63)]*16)]
lines=[str(len(matrix_cases))]
for transpose,a,b in matrix_cases:
    out=[];fault=False
    for i in range(4):
        for j in range(4):
            acc=0
            for k in range(4):
                v=acc+a[i*4+k]*b[(j*4+k) if transpose else (k*4+j)]
                fault |= not (-(1<<127)<=v<(1<<127))
                acc=signed(v,128)
            shifted=acc>>28
            fault |= not (-(1<<63)<=shifted<(1<<63))
            out.append(signed(shifted))
    lines.append(f'{transpose} {int(fault)}')
    lines.extend(hx(v) for v in a+b+out)
(ROOT/'sim/fixtures/matrix_hardware.txt').write_text('\n'.join(lines)+'\n')

data=[signed(int(x,16)) for x in (ROOT/'assets/data.hex').read_text().split()]
pre=data[5547:5592];prezi=data[5592:5610]
bank=data[5610:5710];bankzi=data[5710:5750]
states=[[0]*18 for _ in range(4)]
lines=['24']
for frame in range(24):
    initialize=15 if frame==0 else (1<<(frame%4) if frame%7==0 else 0)
    samples=[rng.randrange(-100000,100000)<<20 for _ in range(4)]
    outputs=[]
    for ch in range(4):
        if initialize>>ch&1:states[ch]=[mul(v,samples[ch]) for v in prezi]
        outputs.append(sos(samples[ch],pre,states[ch]))
    lines.append(f'{initialize:x} '+''.join(hx(v) for v in samples)+' '+''.join(hx(v) for v in outputs))
    lines.extend(hx(v) for state in states for v in state)
(ROOT/'sim/fixtures/sos_pre_hardware.txt').write_text('\n'.join(lines)+'\n')
window=[[rng.randrange(-100000,100000)<<20 for i in range(312)] for ch in range(4)]
(ROOT/'sim/fixtures/sos_window_input.hex').write_text('\n'.join(hx(v) for ch in window for v in ch)+'\n')
lines=['10']
for skip in (0,1):
    for band_id in range(5):
        lines.append(f'{band_id} {skip}')
        for ch in range(4):
            raw=window[ch][62:] if skip else window[ch]
            state=[mul(v,raw[0]) for v in bankzi[band_id*8:band_id*8+8]]
            values=[sos(x,bank[band_id*20:band_id*20+20],state) for x in raw]
            values=values if skip else values[62:]
            assert len(values)==250
            lines.extend(hx(v) for v in values)
(ROOT/'sim/fixtures/sos_window_hardware.txt').write_text('\n'.join(lines)+'\n')
print('OPERATOR FIXTURES:',len(matrix_cases),'matrix cases; 24 prefilter frames; 10 four-channel filter windows')
