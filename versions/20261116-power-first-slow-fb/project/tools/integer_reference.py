"""Bit-exact ISA interpreter and comparisons against the original CPU chain.

The FPGA microcode implements FBCCA. `_fbcca_scores` (imported below) is the
active reference path; `FBTCCAClassifier` is kept only as the FBTCCA
comparison baseline (its TCCA branch is NOT used on the FPGA).
"""
import argparse
import json
import math
from pathlib import Path
import sys
import time

import numpy as np

from generate_microcode import ROOT, SOURCE, F, S
sys.path.insert(0,str(SOURCE))
from ssvep_fpga.denoise import EEGPreprocessor
from ssvep_fpga.algorithm_study import Epoch, FilterBank, _fbcca_scores, _prepare
from ssvep_fpga.fbtcca import FBTCCAClassifier  # FBTCCA comparison baseline only


def signed(v,bits=64):
    v=int(v)&((1<<bits)-1)
    return v-(1<<bits) if v>>(bits-1) else v


def truncdiv(a,b):
    if b==0:raise ArithmeticError('division by zero')
    return (-1 if (a<0) != (b<0) else 1)*(abs(int(a))//abs(int(b)))


def qmul(a,b):
    p=int(a)*int(b)
    return (-1 if p<0 else 1)*((abs(p)+(1<<(F-1)))>>F)


class Interpreter:
    def __init__(self):
        self.profile=json.loads((ROOT/'assets/profile.json').read_text())
        self.mem=[signed(int(v,16)) for v in (ROOT/'assets/data.hex').read_text().split()]
        self.references=[signed(int(v,16),32) for v in (ROOT/'assets/reference.hex').read_text().split()]
        self.code=[int(v,16) for v in (ROOT/'assets/program.hex').read_text().split()]
        self.r=[0]*16;self.pc=0;self.stack=[];self.vden=1;self.vlag=0;self.vperiodic=False;self.outputs=[]
        self.faults=[];self.instructions=0;self.mul_count=0

    def run(self,samples,method=0,reset_first=True,epochs=None,bad=None,resets=None):
        it=iter(enumerate(samples));r=self.r;m=self.mem
        while True:
            pc=self.pc
            if pc==self.profile['error_pc']:
                self.stack=[]
                if not self.faults:self.faults.append(dict(pc=pc,error='bounded solver recovery',sample=getattr(self,'sample_index',None)))
            w=self.code[pc];self.pc+=1;self.instructions+=1
            op=w>>56;d=(w>>52)&15;a=(w>>48)&15;b=(w>>44)&15;c=(w>>40)&15;imm=signed(w,40)
            try:
                if op==0:pass
                elif op==1:r[d]=imm
                elif op==2:r[d]=m[r[a]+imm]
                elif op==3:m[r[a]+imm]=r[d]
                elif op==4:r[d]=r[a]+r[b]
                elif op==5:r[d]=r[a]-r[b]
                elif op==6:r[d]=qmul(r[a],r[b]);self.mul_count+=1
                elif op==7:r[d]=truncdiv(r[a]<<F,r[b])
                elif op==8:
                    if r[a]<0:raise ArithmeticError('sqrt of negative')
                    r[d]=math.isqrt(r[a]<<F)
                elif op==9:r[d]=min(r[a],r[b])
                elif op==10:r[d]=max(r[a],r[b])
                elif op==11:r[d]=r[a]&r[b]
                elif op==12:r[d]=r[a]|r[b]
                elif op==13:r[d]=r[a]>>(imm&63)
                elif op==14:r[d]=signed(r[a]<<(imm&63))
                elif op==15:r[d]=r[a]
                elif op==16:self.pc=imm
                elif op==17:
                    if r[a]==r[b]:self.pc=imm
                elif op==18:
                    if r[a]!=r[b]:self.pc=imm
                elif op==19:
                    if r[a]<r[b]:self.pc=imm
                elif op==20:
                    if r[a]>=r[b]:self.pc=imm
                elif op==21:self.stack.append(self.pc);self.pc=imm
                elif op==22:self.pc=self.stack.pop()
                elif op==23:
                    try:index,x=next(it)
                    except StopIteration:self.pc=pc;return self.outputs
                    for k in range(4):r[k+1]=int(x[k])<<20
                    r[5]=0 if bad is None else int(bad[index])
                    r[6]=int(index==0 and reset_first) if resets is None else int(resets[index])
                    r[7]=1;r[8]=1 if epochs is None else int(epochs[index]);r[9]=method;r[10]=index&65535
                    self.sample_index=index
                elif op==24:
                    self.outputs.append(dict(index=self.sample_index,scores=[r[i]/S for i in range(1,5)],
                                             scores_q=r[1:5].copy()+[r[8]],mask=r[5],epoch=r[6]))
                elif op==25:self.vden=r[a];self.vlag=r[b];self.vperiodic=r[c]!=0
                elif op==26:
                    length=r[c];pa=r[a];pb=r[b];lag=self.vlag
                    if length<=0 or self.vden==0:raise ArithmeticError('invalid vector')
                    xx=np.asarray(m[pa:pa+length],dtype=np.int64)
                    if self.vperiodic:
                        yy=np.asarray([self.references[pb+i%125] for i in range(length)],dtype=np.int64)
                        delayed_y=np.asarray([self.references[pb+(i+lag)%125] for i in range(length)],dtype=np.int64)
                    else:
                        yy=np.asarray(m[pb:pb+length],dtype=np.int64)
                        delayed_y=np.asarray(m[pb+lag:pb+lag+length],dtype=np.int64)
                    if lag:
                        xx=xx-np.asarray(m[pa+lag:pa+lag+length],dtype=np.int64)
                        yy=yy-delayed_y
                    # Python integers emulate the signed 128-bit product accumulator.
                    acc=sum(int(x)*int(y) for x,y in zip(xx,yy))
                    r[d]=truncdiv(acc>>F,self.vden);self.mul_count+=length
                elif op==27:
                    def checked(v):
                        if not -(1<<63)<=v<(1<<63):raise ArithmeticError('SOS overflow')
                        return v
                    x=r[1]
                    for section in range(r[12]):
                        cp=r[10]+5*section;sp=r[11]+2*section;zp=r[13]+2*section
                        z1,z2=m[sp:sp+2]
                        if not r[14]:z1,z2=(checked(qmul(m[zp+k],r[9])) for k in range(2))
                        b0,b1,b2,a1,a2=m[cp:cp+5]
                        y=checked(checked(qmul(b0,x))+z1)
                        m[sp]=checked(checked(checked(qmul(b1,x))-checked(qmul(a1,y)))+z2)
                        m[sp+1]=checked(checked(qmul(b2,x))-checked(qmul(a2,y)))
                        x=y
                    r[1]=x;r[10]+=5*r[12];r[11]+=2*r[12];r[13]+=2*r[12];r[12]=0
                elif op==28:
                    def checked(v):
                        if not -(1<<63)<=v<(1<<63):raise ArithmeticError('block SOS overflow')
                        return v
                    src,dst,cp,zp,seed,length,discard=r[1:8]
                    coeff=m[cp:cp+20]
                    state=[checked(qmul(m[zp+k],seed)) for k in range(8)]
                    for index in range(length):
                        x=m[src+index]
                        for section in range(4):
                            b0,b1,b2,a1,a2=coeff[5*section:5*section+5]
                            y=checked(checked(qmul(b0,x))+state[2*section])
                            z1=checked(checked(checked(qmul(b1,x))-checked(qmul(a1,y)))+state[2*section+1])
                            z2=checked(checked(qmul(b2,x))-checked(qmul(a2,y)))
                            state[2*section]=z1;state[2*section+1]=z2;x=y
                        if index>=discard:m[dst+index-discard]=x
                    r[1]=x;self.mul_count+=8+20*length
                elif op in (31,32):
                    pa,length=(r[1],r[2]) if op==31 else (r[10],r[11])
                    if not (length>0 and length<=65535 and 0<=pa and pa+length<=len(m)):
                        raise ArithmeticError('statistics address')
                    if op==31:
                        acc=0;lo=hi=m[pa]
                        for x in m[pa:pa+length]:
                            acc+=x
                            if not -(1<<63)<=acc<(1<<63):raise ArithmeticError('statistics sum overflow')
                            lo=min(lo,x);hi=max(hi,x)
                        r[1]=truncdiv(acc,length);r[2]=lo;r[3]=hi;r[4]=length<<F
                    else:
                        for index in range(pa,pa+length):
                            x=m[index]-r[2]
                            if not -(1<<63)<=x<(1<<63):raise ArithmeticError('centering overflow')
                            m[index]=x;r[1]=x
                    r[8]=-1;r[10]=pa+length;r[11]=0
                elif op in (29,30):
                    def checked_matrix(v,bits=64):
                        if not -(1<<(bits-1))<=v<(1<<(bits-1)):raise ArithmeticError('matrix overflow')
                        return v
                    pa=r[a];pb=r[b];pc=r[c]
                    if not 0<=pa<=len(m)-16:raise ArithmeticError('matrix address')
                    left=m[pa:pa+16].copy()
                    if op==29:
                        if not 0<=pb<pc<4 or not 0<=imm<=len(m)-2:raise ArithmeticError('rotation arguments')
                        co,si=m[imm:imm+2]
                        for row in range(4):
                            if d and row in (pb,pc):continue
                            x,y=left[4*row+pb],left[4*row+pc]
                            products=[checked_matrix(qmul(u,v)) for u,v in ((co,x),(si,y),(si,x),(co,y))]
                            xp=checked_matrix(products[0]-products[1]);yp=checked_matrix(products[2]+products[3])
                            left[4*row+pb]=xp;left[4*row+pc]=yp
                            if d:left[4*pb+row]=xp;left[4*pc+row]=yp
                        m[pa:pa+16]=left;self.mul_count+=(8 if d else 16)
                    else:
                        if not 0<=pb<=len(m)-16 or not 0<=pc<=len(m)-16:raise ArithmeticError('matrix address')
                        right=m[pb:pb+16].copy();out=[]
                        for row in range(4):
                            for col in range(4):
                                acc=0
                                for k in range(4):
                                    acc=checked_matrix(acc+left[4*row+k]*right[4*col+k if d else 4*k+col],128)
                                out.append(checked_matrix(acc>>F))
                        m[pc:pc+16]=out;self.mul_count+=64
                        self.vden=1;self.vlag=0;self.vperiodic=False
                else:raise ArithmeticError(f'bad opcode {op}')
                if op in (4,5,6,7,8,26) and not -(1<<63)<=r[d]<(1<<63):raise ArithmeticError('overflow')
            except (ArithmeticError,IndexError) as e:
                self.faults.append(dict(pc=pc,error=str(e),sample=getattr(self,'sample_index',None)))
                self.pc=self.profile['error_pc'];self.stack=[]
                if len(self.faults)>10:raise RuntimeError(self.faults)
            r[0]=0


def original_scores(samples,index,n,method,bad=None):
    raw=np.asarray(samples[:index+1],float).T/256
    invalid=(abs(raw)>=150000)
    if bad is not None:
        for ch in range(4):invalid[ch]|=(np.asarray(bad[:index+1],int)&(1<<ch))!=0
    clean=EEGPreprocessor(fs=125).process_channels(raw,np.arange(len(raw.T))/125,invalid_samples=invalid)
    window=clean[:,-n:];rwindow=raw[:,-n:]
    usable=tuple(ch for ch in range(4) if np.all(np.isfinite(window[ch]))
                 and np.max(abs(rwindow[ch]))<150000 and .02<=np.std(window[ch])<=5000
                 and np.ptp(window[ch])<=20000)
    if len(usable)<2:return np.zeros(5),sum(1<<ch for ch in usable)
    epoch=Epoch(0,rwindow,window,clean[:,-(n+62):-n],'synthetic',0)
    prepared=_prepare(epoch,n/125,usable,False,None,125)
    assert prepared is not None,'usable window rejected by original preparation'
    bands=FilterBank(125).transform(*prepared)
    if method:
        clf=FBTCCAClassifier(125,(7,9,11,15,17),harmonics=2,channels=len(usable))
        scores=clf.scores_filtered(bands)
    else:scores=_fbcca_scores(bands,125,(7,9,11,15,17),2,FilterBank(125).weights)
    return scores,sum(1<<ch for ch in usable)


def fixture(label,count,seed=123,kind='normal'):
    rng=np.random.default_rng(seed);t=np.arange(count)/125;f=(7,9,11,15,17)[label]
    amps=np.array([18,24,16,21])[:,None]
    phases=np.array([.1,.6,1.2,-.3])[:,None]
    x=amps*np.sin(2*np.pi*f*t+phases)+.4*amps*np.sin(4*np.pi*f*t+phases*.8)
    x+=rng.normal(0,5,x.shape)+6*np.sin(2*np.pi*25*t)+9*np.sin(2*np.pi*50*t)
    x+=np.array([100,-50,200,-120])[:,None]
    if kind=='one_bad':x[2]=150000
    if kind=='two_bad':x[:2]=150000
    if kind=='three_bad':x[:3]=150000
    if kind=='flat':x[:]=0
    if kind=='correlated':x[:]=x[0]
    if kind=='noise':x=rng.normal(0,12,x.shape)
    if kind=='low_amplitude':x*=.002
    if kind=='history_recovery':x[1,61]=150000
    return np.rint(x.T*256).astype(np.int32)


def main():
    ap=argparse.ArgumentParser();ap.add_argument('--quick',action='store_true');args=ap.parse_args()
    profile=json.loads((ROOT/'assets/profile.json').read_text());n=profile['samples']
    cases=[('normal',label,method) for method in (0,1) for label in range(4)]
    cases += [('one_bad',2,0),('two_bad',3,0),('three_bad',0,0),('flat',0,0),
              ('correlated',1,0),('noise',0,0),('low_amplitude',0,0),
              ('history_recovery',1,0),('history_recovery',1,1)]
    if args.quick:cases=cases[:1]
    reports=[]
    for kind,label,method in cases:
        start=time.monotonic();samples=fixture(label,n+62,kind=kind)
        vm=Interpreter();out=vm.run(samples,method=method)
        if not out:raise AssertionError(f'no output {kind,label,method}')
        result=out[-1];expected,mask=original_scores(samples,result['index'],n,method)
        error=float(np.max(abs(np.asarray(result['scores'])-expected)))
        assert not vm.faults,vm.faults
        assert result['mask']==mask,(result,mask)
        assert error<.002,(kind,label,method,error,result,expected)
        if kind in ('normal','one_bad','correlated'):
            assert np.argmax(result['scores'])==np.argmax(expected)==label,(result,expected)
        report=dict(kind=kind,label=label,method=('fbcca','fbtcca')[method],mask=mask,
                    score_error_max=error,scores=result['scores'],original_scores=expected.tolist(),
                    instructions=vm.instructions,multiplications=vm.mul_count,seconds=time.monotonic()-start)
        reports.append(report);print(json.dumps(report),flush=True)
    (ROOT/'output/reference_validation.json').write_text(json.dumps(reports,indent=2)+'\n')


if __name__=='__main__':main()
