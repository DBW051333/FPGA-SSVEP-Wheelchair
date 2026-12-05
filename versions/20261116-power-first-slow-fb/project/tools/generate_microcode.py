"""Compile SSVEP arithmetic into a bounded FPGA microprogram and numeric ROM.

No Python executes on the target. Assets use the supplied original algorithm.

The generated microcode implements FBCCA (five subbands, two harmonics,
regularized CCA): it computes the Cxx/Cxy covariances, whitens via eigh
(build_eigen / build_whiten), then takes the largest singular value of the
whitened cross-covariance. The TCCA time-local branch is NOT emitted (the
FPGA runs with cca_method=0). `reference` below is the shared sine/cosine
template generator, not an FBTCCA-only routine.
"""
import argparse
import json
from pathlib import Path
import sys

import numpy as np
from scipy import signal

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT/'reference'
sys.path.insert(0, str(SOURCE))
from ssvep_fpga.denoise import EEGPreprocessor
from ssvep_fpga.algorithm_study import FilterBank
from ssvep_fpga.fbtcca import reference  # shared template generator (FBCCA/FBTCCA both use it)

F = 28
S = 1 << F
DATA_DEPTH = 6144
FREQUENCIES=(7,9,11,15,17)
OPS = dict(nop=0, li=1, ld=2, st=3, add=4, sub=5, mul=6, div=7,
           sqrt=8, min=9, max=10, band=11, bor=12, shr=13, shl=14,
           mov=15, jmp=16, beq=17, bne=18, blt=19, bge=20,
           call=21, ret=22, wait=23, emit=24, vset=25, dot=26, sos=27, filter_block=28, matrix_rotate=29, matrix_multiply=30, moments_block=31, center_block=32)


class Compiler:
    def __init__(self, n):
        self.n=n;self.h=62;self.total=n+62;self.ring=n+125
        self.data=[];self.allocs={};self.code=[];self.labels={};self.fix=[];self.serial=0
        self.consts={}

    def alloc(self,name,size=1,values=None):
        start=len(self.data)
        self.data.extend([0]*size if values is None else list(values))
        self.allocs[name]=dict(address=start,words=size)
        setattr(self,name,start)
        return start

    def unique(self,p='L'):
        self.serial+=1;return f'{p}_{self.serial}'

    def label(self,name):
        assert name not in self.labels,name
        self.labels[name]=len(self.code)

    def ins(self,op,d=0,a=0,b=0,c=0,imm=0):
        if isinstance(imm,str):self.fix.append((len(self.code),imm));imm=0
        self.code.append((OPS[op]<<56)|(d<<52)|(a<<48)|(b<<44)|(c<<40)|(int(imm)&((1<<40)-1)))

    def li(self,d,value):self.ins('li',d,imm=value)
    def ld(self,d,addr):self.ins('ld',d,imm=addr)
    def st(self,d,addr):self.ins('st',d,imm=addr)
    def ptrld(self,d,p,offset=0):self.ins('ld',d,a=p,imm=offset)
    def ptrst(self,d,p,offset=0):self.ins('st',d,a=p,imm=offset)
    def const(self,d,value):
        q=int(np.rint(float(value)*S))
        if q not in self.consts:self.consts[q]=self.alloc(f'const_{len(self.consts)}',1,[q])
        self.ld(d,self.consts[q])
    def op(self,op,d,a,b=0):self.ins(op,d,a,b)
    def branch(self,op,a,b,label):self.ins(op,a=a,b=b,imm=label)
    def jump(self,label):self.ins('jmp',imm=label)
    def call(self,label):self.ins('call',imm=label)
    def inc(self,d,amount=1,scratch=8):
        self.li(scratch,amount);self.op('add',d,d,scratch)
    def zero(self,addr):self.st(0,addr)
    def copy(self,src,dst):self.ld(1,src);self.st(1,dst)
    def dot(self,d,aa,bb,length=None):
        self.li(10,aa);self.li(11,bb);self.li(12,self.n if length is None else length)
        self.ins('dot',d,a=10,b=11,c=12)
    def cov(self,aa,bb):
        self.li(1,aa);self.li(2,bb);self.call('covariance')
    def matrix_copy(self,src,dst):
        for k in range(16):self.copy(src+k,dst+k)
    def mm(self,aa,bb,out,transpose_b=False):
        # Load both 4x4 operands once; a dedicated controller owns the MAC.
        self.li(10,aa);self.li(11,bb);self.li(9,out)
        self.ins('matrix_multiply',d=int(transpose_b),a=10,b=11,c=9)

    def build(self):
        n,h,total,ring=self.n,self.h,self.total,self.ring
        pre=EEGPreprocessor(fs=125)
        bank=FilterBank(125)
        q=lambda a:[int(np.rint(float(x)*S)) for x in np.asarray(a).ravel()]
        # Explicitly allocated state is initialized by firmware, not FPGA reset RAM clears.
        for name,size in [('WP',1),('COUNT',1),('HOP',1),('ACTIVE',1),('EPOCH',1),('METHOD',1),
                          ('RAWBAD',1),('RESETFLAG',1),('SEQ',1),('INPUT',4),('INIT',4),('PSTATE',72),
                          ('MEANS',4),('GOOD',4),('HISTBAD',4),('HISTORY_SKIP',1),
                          ('MASK',1),('GOODCOUNT',1),('BAND',1),('TARGET',1),
                          ('LOCAL',1),('SX',1),('SQRTX',1),('BM',4),('SCORES',5),('BANKSTATE',8),
                          ('LPTR',1),('OPTR',1),('FIRST',1),('REFERENCE_BASE',1),('CXX',16),('CXY',16),('WX',16),
                          ('WY',16),('T',16),('M',16),('G',16),('BT',16),('J',16),('V',16),
                          ('INV',4),('ROT',5),('CLEAN',4*ring),('BAD',4*ring),
                          ('X',4*total),('XB',4*n)]:self.alloc(name,size)
        self.alloc('PRE',45,q(pre.sos[:,[0,1,2,4,5]]))
        self.alloc('PREZI',18,q(signal.sosfilt_zi(pre.sos)))
        self.alloc('BANKCOEF',100,q(np.stack([s[:,[0,1,2,4,5]] for s in bank.sos])))
        self.alloc('BANKZI',40,q(np.stack([signal.sosfilt_zi(s) for s in bank.sos])))
        self.references=q(np.stack([reference(f,125,125,2).T for f in FREQUENCIES]))
        self.alloc('WEIGHTS',10,q(np.r_[bank.weights,np.arange(1,6,dtype=float)**-2.25+.25]))
        self.alloc('TRI',11,q([(1-(lag/12)**3)**3 for lag in range(1,12)]))
        whiten=[]
        for local in (False,True):
            for f in FREQUENCIES:
                y=reference(f,125,n,2).T
                if local:
                    yy=np.zeros((4,4))
                    for lag in range(1,12):
                        dy=y[:,:-lag]-y[:,lag:]
                        yy+=(1-(lag/12)**3)**3*(dy@dy.T)/n
                else:
                    y-=y.mean(axis=1,keepdims=True);yy=y@y.T/n
                yy+=1e-6*max(np.trace(yy)/4,1)*np.eye(4)
                ev,u=np.linalg.eigh(yy)
                w=(u*(1/np.sqrt(np.maximum(ev,1e-6*max(ev.max(),1))))[None,:])@u.T
                whiten.extend(q(w))
        self.alloc('YWHITEN',160,whiten)
        self.li(1,0)
        for addr in range(self.WP,self.CLEAN):self.zero(addr)
        self.label('main')
        self.ins('wait')
        for ch in range(4):self.st(ch+1,self.INPUT+ch)
        for r,addr in [(5,self.RAWBAD),(6,self.RESETFLAG),(7,self.ACTIVE),(8,self.EPOCH),(9,self.METHOD),(10,self.SEQ)]:self.st(r,addr)
        noreset=self.unique();self.branch('beq',6,0,noreset)
        self.zero(self.COUNT);self.zero(self.HOP);self.label(noreset)
        # Continuous causal preprocessing, per-channel state and clipping resets.
        for ch in range(4):
            invalid=self.unique('bad');done=self.unique('channel_done')
            self.ld(1,self.INPUT+ch);self.ld(2,self.RAWBAD);self.li(3,1<<ch);self.op('band',2,2,3)
            self.branch('bne',2,0,invalid)
            self.const(2,150000);self.branch('bge',1,2,invalid)
            self.const(2,-150000);self.branch('bge',2,1,invalid)
            self.op('mov',9,1);self.li(10,self.PRE);self.li(11,self.PSTATE+ch*18)
            self.li(12,9);self.li(13,self.PREZI);self.ld(14,self.INIT+ch);self.call('iir')
            self.li(2,1);self.st(2,self.INIT+ch);self.li(3,0);self.jump(done)
            self.label(invalid);self.zero(self.INIT+ch);self.li(1,0);self.li(3,1)
            self.label(done);self.ld(2,self.WP)
            self.ptrst(1,2,self.CLEAN+ch*ring);self.ptrst(3,2,self.BAD+ch*ring)
        self.ld(1,self.WP);self.inc(1);self.li(2,ring);nowrap=self.unique()
        self.branch('blt',1,2,nowrap);self.li(1,0);self.label(nowrap);self.st(1,self.WP)
        self.ld(1,self.ACTIVE);active=self.unique();self.branch('bne',1,0,active)
        self.zero(self.COUNT);self.zero(self.HOP);self.jump('main');self.label(active)
        self.ld(1,self.COUNT);self.li(2,total);full=self.unique();self.branch('bge',1,2,full)
        self.inc(1);self.st(1,self.COUNT);self.branch('blt',1,2,'main');self.jump('classify')
        self.label(full);self.ld(1,self.HOP);self.inc(1,2);self.st(1,self.HOP);self.li(2,125)
        self.branch('blt',1,2,'main');self.op('sub',1,1,2);self.st(1,self.HOP)
        self.label('classify');self.zero(self.MASK);self.zero(self.GOODCOUNT);self.zero(self.HISTORY_SKIP)
        for ch in range(4):
            self.ld(1,self.WP);self.li(2,total);self.op('sub',1,1,2)
            positive=self.unique();self.branch('bge',1,0,positive);self.inc(1,ring);self.label(positive)
            self.li(2,0);self.li(4,0);self.li(5,0)
            loop=self.unique('snapshot');self.label(loop)
            self.ptrld(3,1,self.CLEAN+ch*ring);self.ptrst(3,2,self.X+ch*total)
            self.li(8,h);hist=self.unique();histdone=self.unique();self.branch('blt',2,8,hist)
            self.ptrld(3,1,self.BAD+ch*ring);self.op('add',4,4,3);self.jump(histdone)
            self.label(hist);self.ptrld(3,1,self.BAD+ch*ring);self.op('add',5,5,3);self.label(histdone)
            self.inc(1);self.li(8,ring);wrapped=self.unique();self.branch('blt',1,8,wrapped)
            self.li(1,0);self.label(wrapped);self.inc(2);self.li(8,total);self.branch('blt',2,8,loop)
            self.st(4,self.GOOD+ch) # temporarily the analysis-window bad-sample count
            self.st(5,self.HISTBAD+ch)
            self.li(1,self.X+ch*total+h);self.li(2,n);self.call('moments')
            # moments -> r1 mean, r2 min, r3 max; covariance diagonal separately.
            self.st(1,self.MEANS+ch);self.op('sub',3,3,2);self.st(3,self.ROT)
            self.li(2,n);self.ins('vset',a=2)
            self.dot(2,self.X+ch*total+h,self.X+ch*total+h)
            self.ld(1,self.MEANS+ch);self.op('mul',3,1,1);self.op('sub',2,2,3)
            bad=self.unique('unusable');ok=self.unique('quality_done')
            self.ld(3,self.GOOD+ch);self.branch('bne',3,0,bad)
            self.const(3,.02**2);self.branch('blt',2,3,bad)
            self.const(3,5000**2);self.branch('blt',3,2,bad)
            self.ld(2,self.ROT);self.const(3,20000);self.branch('blt',3,2,bad)
            self.li(1,1);self.st(1,self.GOOD+ch);self.ld(1,self.GOODCOUNT);self.inc(1);self.st(1,self.GOODCOUNT)
            self.ld(1,self.MASK);self.li(2,1<<ch);self.op('bor',1,1,2);self.st(1,self.MASK)
            # _prepare discards ALL history if any selected channel has a NaN
            # in history. Excluded channels must not change this decision.
            self.ld(1,self.HISTBAD+ch);history_good=self.unique();self.branch('beq',1,0,history_good)
            self.li(1,1);self.st(1,self.HISTORY_SKIP);self.label(history_good);self.jump(ok)
            self.label(bad);self.zero(self.GOOD+ch);self.label(ok)
            # The same analysis-window mean is removed from both history and EEG.
            self.li(10,self.X+ch*total);self.li(11,total);self.ld(2,self.MEANS+ch)
            self.ins('center_block')
        self.ld(1,self.GOODCOUNT);self.li(2,2);self.branch('blt',1,2,'invalid_window')
        for k in range(5):self.zero(self.SCORES+k)
        self.zero(self.BAND)
        self.label('band_loop')
        self.zero(self.LOCAL);self.ld(1,self.METHOD);notlocal=self.unique();self.branch('beq',1,0,notlocal)
        self.ld(1,self.BAND);self.branch('bne',1,0,notlocal);self.li(1,1);self.st(1,self.LOCAL);self.label(notlocal)
        for ch in range(4):
            # One hardware transaction processes a complete channel/subband.
            self.ld(7,self.HISTORY_SKIP);with_history=self.unique();self.branch('beq',7,0,with_history)
            self.li(7,h);self.label(with_history)
            self.li(1,self.X+ch*total);self.op('add',1,1,7)
            self.li(6,total);self.op('sub',6,6,7);self.li(2,self.XB+ch*n)
            self.ld(3,self.BAND);self.ins('shl',3,a=3,imm=2);self.op('mov',8,3)
            self.ins('shl',3,a=3,imm=2);self.op('add',3,3,8);self.inc(3,self.BANKCOEF)
            self.ld(4,self.BAND);self.ins('shl',4,a=4,imm=3);self.inc(4,self.BANKZI)
            self.ptrld(5,1);self.li(8,h);self.op('sub',7,8,7)
            self.ins('filter_block')
            self.li(1,self.XB+ch*n);self.li(2,n);self.call('moments');self.st(1,self.BM+ch)
        # Cxx uses one shared solve per subband, not one per candidate.
        for i in range(4):
            for j in range(i,4):
                zero=self.unique();done=self.unique()
                self.ld(1,self.GOOD+i);self.branch('beq',1,0,zero);self.ld(1,self.GOOD+j);self.branch('beq',1,0,zero)
                self.cov(self.XB+i*n,self.XB+j*n)
                self.ld(2,self.LOCAL);nocenter=self.unique();self.branch('bne',2,0,nocenter)
                self.ld(2,self.BM+i);self.ld(3,self.BM+j);self.op('mul',2,2,3);self.op('sub',1,1,2);self.label(nocenter)
                self.jump(done);self.label(zero);self.li(1,0);self.label(done)
                self.st(1,self.CXX+i*4+j);self.st(1,self.CXX+j*4+i)
        self.const(1,0)
        for i in range(4):self.ld(2,self.CXX+5*i);self.op('add',1,1,2)
        self.ld(2,self.GOODCOUNT);self.ins('shl',2,a=2,imm=F);self.op('div',1,1,2)
        self.const(2,1);self.op('max',1,1,2);self.st(1,self.SX);self.op('sqrt',2,1);self.st(2,self.SQRTX)
        for i in range(4):
            for j in range(4):
                self.ld(1,self.CXX+i*4+j);self.ld(2,self.SX);self.op('div',1,1,2)
                if i==j:self.const(2,1e-6);self.op('add',1,1,2)
                self.st(1,self.J+i*4+j)
        self.call('eigen');self.call('whiten')
        self.zero(self.TARGET)
        self.label('target_loop')
        # A 125-entry periodic reference is read directly by the vector port.
        # Compute target*500 once; each of its four features has 125 entries.
        self.ld(1,self.TARGET);self.ins('shl',2,a=1,imm=9);self.ins('shl',3,a=1,imm=3)
        self.op('sub',2,2,3);self.ins('shl',3,a=1,imm=2);self.op('sub',2,2,3)
        self.st(2,self.REFERENCE_BASE)
        for i in range(4):
            for j in range(4):
                bad=self.unique();done=self.unique();self.ld(1,self.GOOD+i);self.branch('beq',1,0,bad)
                self.li(1,self.XB+i*n);self.ld(2,self.REFERENCE_BASE);self.inc(2,j*125)
                self.call('reference_covariance');self.jump(done);self.label(bad);self.li(1,0);self.label(done)
                self.st(1,self.CXY+i*4+j)
        # Offline reference whitening depends only on N/frequency/local range.
        self.ld(10,self.TARGET);self.ins('shl',10,a=10,imm=4)
        self.ld(11,self.LOCAL);self.ins('shl',12,a=11,imm=6);self.ins('shl',11,a=11,imm=4);self.op('add',11,11,12);self.op('add',10,10,11);self.inc(10,self.YWHITEN)
        for k in range(16):self.ptrld(1,10,k);self.st(1,self.WY+k)
        self.mm(self.WX,self.CXY,self.T)
        for k in range(16):self.ld(1,self.T+k);self.ld(2,self.SQRTX);self.op('div',1,1,2);self.st(1,self.T+k)
        self.mm(self.T,self.WY,self.M);self.mm(self.M,self.M,self.J,transpose_b=True)
        self.call('eigen_values');self.li(1,0)
        for i in range(4):self.ld(2,self.J+5*i);self.op('max',1,1,2)
        self.const(2,1);self.op('min',1,1,2)
        self.ld(10,self.BAND);self.ld(2,self.METHOD);fbweight=self.unique();self.branch('beq',2,0,fbweight)
        self.inc(10,5);self.label(fbweight);self.ptrld(2,10,self.WEIGHTS);self.op('mul',1,1,2)
        self.ld(10,self.TARGET);self.ptrld(2,10,self.SCORES);self.op('add',1,1,2);self.ptrst(1,10,self.SCORES)
        self.inc(10);self.st(10,self.TARGET);self.li(2,5);self.branch('blt',10,2,'target_loop')
        self.ld(1,self.BAND);self.inc(1);self.st(1,self.BAND);self.li(2,5);self.branch('blt',1,2,'band_loop')
        for i in range(4):self.ld(i+1,self.SCORES+i)
        self.ld(8,self.SCORES+4)
        self.ld(5,self.MASK);self.ld(6,self.EPOCH);self.ld(7,self.SEQ);self.ins('emit');self.jump('main')
        self.label('invalid_window')
        for i in range(1,5):self.li(i,0)
        self.li(8,0)
        self.ld(5,self.MASK);self.ld(6,self.EPOCH);self.ld(7,self.SEQ);self.ins('emit');self.jump('main')
        self.label('numeric_error')
        self.zero(self.COUNT);self.zero(self.HOP)
        for ch in range(4):self.zero(self.INIT+ch)
        self.jump('invalid_window')
        self.build_iir();self.build_moments();self.build_covariance();self.build_eigen();self.build_eigen(vectors=False);self.build_whiten()
        for index,label in self.fix:self.code[index]|=self.labels[label]
        assert len(self.code)<=4096,len(self.code)
        assert len(self.data)<=DATA_DEPTH,len(self.data)
        return self

    def build_iir(self):
        self.label('iir');self.label('iir_section')
        self.ins('sos');self.ins('ret')

    def build_moments(self):
        self.label('moments');self.ins('moments_block');self.ins('ret')

    def build_covariance(self):
        self.label('covariance');self.li(7,0);self.jump('cov_common')
        self.label('reference_covariance');self.li(7,1)
        self.label('cov_common');self.op('mov',10,1);self.op('mov',11,2);self.li(15,self.n)
        local=self.unique();self.ld(3,self.LOCAL);self.branch('bne',3,0,local)
        self.ins('vset',a=15,c=7);self.ins('dot',1,a=10,b=11,c=15);self.ins('ret')
        self.label(local);self.li(12,1);self.li(13,0)
        loop=self.unique();self.label(loop);self.op('sub',14,15,12);self.ins('vset',a=15,b=12,c=7)
        self.ins('dot',2,a=10,b=11,c=14);self.li(3,self.TRI-1);self.op('add',3,3,12)
        self.ptrld(3,3);self.op('mul',2,2,3);self.op('add',13,13,2);self.inc(12);self.li(3,12)
        self.branch('blt',12,3,loop);self.op('mov',1,13);self.ins('ret')

    def matrix_address(self,d,row,col,base,scratch=8):
        self.ins('shl',d,a=row,imm=2);self.op('add',d,d,col);self.inc(d,base,scratch)

    def build_eigen(self,vectors=True):
        self.label('eigen' if vectors else 'eigen_values')
        if vectors:
            for i in range(4):
                for j in range(4):self.const(1,float(i==j));self.st(1,self.V+i*4+j)
        self.li(15,12);sweep=self.unique('sweep');self.label(sweep);self.li(12,0)
        ploop=self.unique();self.label(ploop);self.op('mov',13,12);self.inc(13)
        qloop=self.unique();self.label(qloop)
        self.matrix_address(10,12,13,self.J);self.ptrld(1,10) # apq
        self.op('sub',2,0,1);self.op('max',2,2,1);self.const(3,1/S)
        skip=self.unique('skip_rotation');self.branch('blt',2,3,skip)
        self.st(1,self.ROT+2)
        self.matrix_address(10,12,12,self.J);self.ptrld(2,10)
        self.matrix_address(10,13,13,self.J);self.ptrld(3,10);self.op('sub',4,3,2) # delta
        # Normalize the rotation vector before squaring. Without this, two
        # almost equal eigenvalues can underflow d*d and apq*apq to zero.
        self.const(6,2);self.op('mul',1,1,6)
        self.op('sub',5,0,4);self.op('max',5,5,4)
        self.op('sub',6,0,1);self.op('max',6,6,1);self.op('max',7,5,6)
        self.op('div',4,4,7);self.op('div',1,1,7)
        self.op('mul',5,4,4);self.op('mul',6,1,1)
        self.op('add',5,5,6);self.op('sqrt',5,5)
        positive=self.unique();self.branch('bge',4,0,positive);self.op('sub',5,0,5);self.label(positive)
        self.op('add',5,5,4);self.op('div',1,1,5) # t
        self.st(1,self.ROT+3);self.op('mul',5,1,1);self.const(6,1);self.op('add',5,5,6)
        self.op('sqrt',5,5);self.op('div',5,6,5);self.op('mul',6,1,5)
        self.st(5,self.ROT);self.st(6,self.ROT+1) # c,s
        self.ld(2,self.ROT+2);self.op('mul',1,1,2) # t*apq
        self.matrix_address(10,12,12,self.J);self.ptrld(2,10);self.op('sub',2,2,1);self.ptrst(2,10)
        self.matrix_address(10,13,13,self.J);self.ptrld(2,10);self.op('add',2,2,1);self.ptrst(2,10)
        self.matrix_address(10,12,13,self.J);self.ptrst(0,10)
        self.matrix_address(10,13,12,self.J);self.ptrst(0,10)
        self.li(10,self.J);self.ins('matrix_rotate',d=1,a=10,b=12,c=13,imm=self.ROT)
        if vectors:
            self.li(10,self.V);self.ins('matrix_rotate',a=10,b=12,c=13,imm=self.ROT)
        self.label(skip);self.inc(13);self.li(1,4);self.branch('blt',13,1,qloop)
        self.inc(12);self.li(1,3);self.branch('blt',12,1,ploop)
        self.inc(15,-1);self.branch('bne',15,0,sweep)
        # Fail closed if the bounded eigensolver has not diagonalized its input.
        for i in range(4):
            for j in range(i+1,4):
                self.ld(1,self.J+4*i+j);self.op('sub',2,0,1);self.op('max',1,1,2)
                self.const(2,5e-7);self.branch('blt',2,1,'numeric_error')
        self.ins('ret')

    def rotation(self,base,symmetric):
        self.matrix_address(10,14,12,base);self.ptrld(1,10)
        self.matrix_address(11,14,13,base);self.ptrld(2,11)
        self.ld(3,self.ROT);self.ld(4,self.ROT+1)
        self.op('mul',5,3,1);self.op('mul',6,4,2);self.op('sub',5,5,6)
        self.op('mul',6,4,1);self.op('mul',7,3,2);self.op('add',6,6,7)
        self.ptrst(5,10);self.ptrst(6,11)
        if symmetric:
            self.matrix_address(10,12,14,base);self.ptrst(5,10)
            self.matrix_address(10,13,14,base);self.ptrst(6,10)

    def build_whiten(self):
        self.label('whiten');self.const(1,1);self.ld(2,self.SX);self.op('div',1,1,2)
        for k in range(4):self.ld(2,self.J+5*k);self.op('max',1,1,2)
        self.const(2,1e-6);self.op('mul',1,1,2);self.st(1,self.ROT+4)
        for k in range(4):
            self.ld(1,self.J+5*k);self.ld(2,self.ROT+4);self.op('max',1,1,2);self.op('sqrt',1,1)
            self.const(2,1);self.op('div',1,2,1);self.st(1,self.INV+k)
        for i in range(4):
            for j in range(i,4):
                self.li(4,0)
                for k in range(4):
                    self.ld(1,self.V+i*4+k);self.ld(2,self.V+j*4+k);self.op('mul',1,1,2)
                    self.ld(2,self.INV+k);self.op('mul',1,1,2);self.op('add',4,4,1)
                self.st(4,self.WX+i*4+j);self.st(4,self.WX+j*4+i)
        self.ins('ret')

    def save(self):
        assets=ROOT/'assets';assets.mkdir(exist_ok=True)
        if len(self.data)>DATA_DEPTH:raise ValueError('Profile exceeds configured RAM depth')
        low_depth=4096 if DATA_DEPTH==6144 else 8192
        for name,values,length in [('program',self.code,3072),('data',self.data,DATA_DEPTH)]:
            padded=values+[0]*(length-len(values))
            (assets/f'{name}.hex').write_text(''.join(f'{v&((1<<64)-1):016x}\n' for v in padded))
        # The reference model reads one logical image; RTL reads two physical banks.
        padded=self.data+[0]*(DATA_DEPTH-len(self.data))
        for name,values in [('data_low',padded[:low_depth]),('data_high',padded[low_depth:])]:
            (assets/f'{name}.hex').write_text(''.join(f'{v&((1<<64)-1):016x}\n' for v in values))
        refs=self.references+[0]*(3072-len(self.references))
        (assets/'reference.hex').write_text(''.join(f'{v&((1<<32)-1):08x}\n' for v in refs))
        profile=dict(frequencies=FREQUENCIES,seconds=self.n//125,samples=self.n,history=self.h,frac=F,
                     code_words=len(self.code),data_words=len(self.data),data_depth=DATA_DEPTH,reference_period=125,error_pc=self.labels['numeric_error'],
                     allocations=self.allocs,labels=self.labels)
        (assets/'profile.json').write_text(json.dumps(profile,indent=2)+'\n')
        (ROOT/'src/ssvep_profile.vh').write_text(
            f'`define SSVEP_ERROR_PC {self.labels["numeric_error"]}\n`define SSVEP_WINDOW_N {self.n}\n')
        print(json.dumps({k:v for k,v in profile.items() if k not in ('allocations','labels')},indent=2))


if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('--seconds',type=int,choices=(2,3,4),default=2)
    args=ap.parse_args();Compiler(args.seconds*125).build().save()
