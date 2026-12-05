from pathlib import Path
import sys
import numpy as np
from scipy.signal import get_window, sosfilt_zi

project = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(project.parents[1] / 'SSVEP_FPGA' / 'reference'))
from ssvep_fpga.denoise import EEGPreprocessor

from scipy.signal import butter
sos = EEGPreprocessor(4,125.,low_hz=3.,high_hz=40.).sos
alpha = butter(2,(8.,12.),fs=125.,btype='bandpass',output='sos')
beta = butter(2,(13.,30.),fs=125.,btype='bandpass',output='sos')
zi = np.vstack([sosfilt_zi(s) for s in (sos,alpha,beta)])
sos = np.vstack((sos,alpha,beta))
assert len(sos) == 13
data = np.rint(np.column_stack((sos[:,[0,1,2,4,5]],zi)).ravel()*2**26)
(project/'assets/attention_sos.hex').write_text(''.join(f'{int(v)&0xffffffff:08x}\n' for v in data))
