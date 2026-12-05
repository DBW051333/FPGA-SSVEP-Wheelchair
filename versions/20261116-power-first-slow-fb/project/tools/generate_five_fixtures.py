from pathlib import Path
import json
from integer_reference import Interpreter,fixture,original_scores
from generate_microcode import ROOT

def main():
 out=ROOT/'sim/fixtures'
 profile=json.loads((ROOT/'assets/profile.json').read_text());n=profile['samples'];count=n+187
 reports=[]
 for j in range(6):
  label=j if j<5 else 0;method=int(j==5)
  samples=fixture(label,count)
  vm=Interpreter();results=vm.run(samples,method=method)
  assert not vm.faults and len(results)==3,(label,vm.faults)
  for r in results:
   assert max(range(5),key=lambda k:r['scores_q'][k])==label
   import numpy as np
   expected=original_scores(samples,r['index'],n,method)[0]
   assert max(abs(np.asarray(r['scores_q'])/(2**28)-expected))<1e-6,(label,method,r['index'])
  (out/f'five_{j}.input.txt').write_text(f'{count} {method}\n'+''.join(' '.join(map(str,row))+f' 0 {int(i==0)} 1\n' for i,row in enumerate(samples)))
  (out/f'five_{j}.expected.txt').write_text(''.join(' '.join(map(str,[r['index'],r['mask'],r['epoch'],*r['scores_q']]))+'\n' for r in results))
  reports.append(dict(label=label,method=method,checks=results))
  print('FIVE FIXTURE',label,method,flush=True)
 (out/'five_oracle.json').write_text(json.dumps(reports,indent=2))
 # Exact integer oracle for the existing UART wire fixture, including score5.
 raw=bytes(int(v,16) for v in (out/'replay_bytes.hex').read_text().split())[:(count+1)*66]
 (out/'replay_bytes.hex').write_text(''.join(f'{v:02x}\n' for v in raw))
 samples=[]
 for offset in range(66,len(raw),66):
  packet=raw[offset:offset+33]
  samples.append([(int.from_bytes(packet[2+3*c:5+3*c],'big',signed=True)*96000011+8388608)>>24 for c in range(4)])
 vm=Interpreter();results=vm.run(samples)
 assert not vm.faults and len(results)==3
 (out/'replay_scores5.hex').write_text(''.join(f'{v&((1<<64)-1):016x}\n' for r in results for v in r['scores_q']))
 print('UART FIVE ORACLE PASS',flush=True)

if __name__=='__main__':main()

