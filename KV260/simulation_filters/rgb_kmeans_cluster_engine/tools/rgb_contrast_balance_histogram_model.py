"""Bit-accurate reference model of rgb_contrast_balance_histogram.sv (single frame).
usage: python rgb_contrast_balance_histogram_model.py in.bmp out.png [in.hex]
       [--out_lo=0] [--out_hi=255] [--min_span=64] [--gmax=12288] [--strength=16]"""
import sys, numpy as np
from PIL import Image
GF, LO_SHIFT, HI_SHIFT = 12, 8, 8
def measure(a):
    a=a.astype(np.int64); y=(77*a[...,0]+150*a[...,1]+29*a[...,2])>>8; N=y.size
    cum=np.cumsum(np.bincount(y.ravel(),minlength=256))
    lo=int(np.nonzero(cum>=(N>>LO_SHIFT)+1)[0][0]); hi=int(np.nonzero(cum>=N-(N>>HI_SHIFT))[0][0])
    return lo,hi
def params(lo,hi,out_lo=0,out_hi=255,min_span=64,gmax=0x3000,strength=16):
    elo=(lo*strength)>>4; ehi=255-(((255-hi)*strength)>>4)
    if ehi<elo+min_span:
        mid=(elo+ehi)>>1; elo=max(mid-(min_span>>1),0); ehi=min(elo+min_span,255)
    g=((out_hi-out_lo)<<GF)//(ehi-elo); return elo,min(g,gmax)
def apply(a,elo,g,out_lo=0):
    d=np.clip(a.astype(np.int64)-elo,0,None)*g
    return np.clip(((d+(1<<(GF-1)))>>GF)+out_lo,0,255).astype(np.uint8)
if __name__=="__main__":
    kw={k[2:].split('=')[0]:int(k.split('=')[1]) for k in sys.argv if k.startswith('--')}
    args=[x for x in sys.argv[1:] if not x.startswith('--')]
    a=np.asarray(Image.open(args[0]).convert('RGB')); lo,hi=measure(a); elo,g=params(lo,hi,**kw)
    print(f"measured lo={lo} hi={hi} -> black point={elo} gain={g/4096:.3f}")
    Image.fromarray(apply(a,elo,g,kw.get('out_lo',0))).save(args[1])
    if len(args)>2: open(args[2],'w').write(''.join('%02X%02X%02X\n'%tuple(p) for p in a.reshape(-1,3)))
