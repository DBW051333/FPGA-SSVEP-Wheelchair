from pathlib import Path
import sys
import numpy as np
from scipy import signal

root = Path.cwd()
sys.path.insert(0,str(root.parents[1]/'SSVEP_FPGA'/'reference'))
from ssvep_fpga.denoise import EEGPreprocessor
from ssvep_fpga.attention import AttentionEstimator, extract_features

def iir_band(clean, limits):
    sos = signal.butter(2,limits,fs=125,btype='bandpass',output='sos')
    zi = signal.sosfilt_zi(sos)
    y = np.full_like(clean,np.nan)
    for i,c in enumerate(clean):
        ok = np.isfinite(c)
        starts = np.flatnonzero(ok & ~np.r_[False,ok[:-1]])
        ends = 1 + np.flatnonzero(ok & ~np.r_[ok[1:],False])
        for a,b in zip(starts,ends):
            y[i,a:b] = signal.sosfilt(sos,c[a:b],zi=zi*c[a])[0]
    return y

def check(x):
    pre = EEGPreprocessor(4,125,low_hz=3,high_hz=40)
    clean = pre.process_channels(x,np.arange(x.shape[1])/125,invalid_samples=abs(x)>=150000)
    a,b = iir_band(clean,(8,12)),iir_band(clean,(13,30))
    est,pc = AttentionEstimator(),AttentionEstimator()
    values,errors = [],[]
    for end in range(500,x.shape[1]+1,25):
        sl = slice(end-500,end)
        bad = ~np.isfinite(clean[:,sl]) | (abs(clean[:,sl])>=10000) | (abs(a[:,sl])>=10000) | (abs(b[:,sl])>=10000)
        pa,pb = (a[:,sl]**2).mean(1),(b[:,sl]**2).mean(1)
        keep = ~bad.any(1) & ((pa+pb)>=.05**2)
        assert keep.sum() >= 2
        score = est.update(pa[keep].mean(),pb[keep].mean(),end/125)
        feat = extract_features(x[:,sl],clean[:,sl])
        exact = pc.update(feat.alpha,feat.beta,end/125)
        values.append((int(keep.sum())<<8)|round(score))
        errors.append(abs(exact-score))
    return values, errors

def read(name,n):
    return np.array([int(v,16) for v in (root/'sim'/name).read_text().split()],dtype=np.uint32).view(np.int32).reshape(n,4).T

x = read('attention_samples.hex',1500)/256
values,errors = check(x)
(root/'sim/attention_expected.hex').write_text(''.join(f'{v:04x}\n' for v in values))
print(f'Windows {len(values)}. Absolute score error vs full PC, mean={np.mean(errors):.3f}, max={max(errors):.3f}')
x = np.floor(np.trunc(read('mixed.hex',500)/256*8388607/187500)*96000011/2**24+.5)/256
print(f'First mixed UART window score={check(x)[0][0]&255}')
