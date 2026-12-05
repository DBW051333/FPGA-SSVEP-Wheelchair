from pathlib import Path
import sys
import numpy as np
from scipy import signal
root=Path.cwd()
sys.path.insert(0,str(root.parents[1]/'SSVEP_FPGA'/'reference'))
from ssvep_fpga.attention import AttentionEstimator,band_power,usable_attention_channels,extract_features
from ssvep_fpga.denoise import EEGPreprocessor
t=np.arange(1500)/125
rng=np.random.default_rng(449)
x=np.array([20*np.sin(2*np.pi*10*t+i*.3)+(18+10*(t>=6))*np.sin(2*np.pi*18*t+i*.2)+10*np.sin(2*np.pi*25*t)+15*np.sin(2*np.pi*50*t)+rng.normal(0,3,t.size)+250*i for i in range(4)])
x[3,600:625]=160000
raw=np.rint(x*256).astype(int)
x=raw/256
p=EEGPreprocessor(4,125.,low_hz=3.,high_hz=40.)
clean=p.process_channels(x,t,invalid_samples=abs(x)>=150000)
e=AttentionEstimator()
pc=AttentionEstimator()
g=[]
errs=[]
for end in range(500,len(t)+1,25):
 sl=slice(end-500,end)
 mask=usable_attention_channels(x[:,sl],clean[:,sl])
 exact=extract_features(x[:,sl],clean[:,sl],125.)
 fv,pv=signal.welch(clean[list(mask),sl],fs=125.,nperseg=256,noverlap=128,axis=1)
 psd=pv.mean(axis=0)
 value=e.update(band_power(fv,psd,8,12),band_power(fv,psd,13,30,exclude=(24.3,25.7)),end/125)
 pv=pc.update(exact.alpha,exact.beta,end/125)
 errs.append(abs(value-pv))
 g.append((len(mask)<<8)|round(value))
def write(name,values,width):
 (root/'sim'/name).write_text(''.join(f'{int(v)&((1<<width)-1):0{width//4}x}\n' for v in values))
write('attention_samples.hex',raw.T.ravel(),32)
write('attention_expected.hex',g,16)
print('windows',len(g),'wavelet omission score difference mean/max',np.mean(errs),max(errs))
