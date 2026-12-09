"""Bit-accurate reference model of rgb_black_level_pedestal_removal.sv (single frame).
usage: python rgb_black_level_pedestal_removal_model.py in.bmp out.png [in.hex] [--link]"""
import sys, numpy as np
from PIL import Image
GF, BL_MAX, PCT_SHIFT, MAXV = 12, 64, 10, 255
def levels(a, link=False):
    a=a.reshape(-1,3); tgt=(len(a)>>PCT_SHIFT)+1; L=[]
    for c in range(3):
        cum=np.cumsum(np.bincount(a[:,c],minlength=256)[:BL_MAX+1]); i=np.nonzero(cum>=tgt)[0]
        L.append(int(i[0]) if len(i) else BL_MAX)
    return [min(L)]*3 if link else L
def apply(a,L):
    g=np.array([(MAXV<<GF)//(MAXV-l) for l in L],np.int64)
    p=np.clip(a.astype(np.int64)-np.array(L),0,None)*g
    return np.clip((p+(1<<(GF-1)))>>GF,0,MAXV).astype(np.uint8), g
if __name__=="__main__":
    args=[x for x in sys.argv[1:] if not x.startswith('--')]
    a=np.asarray(Image.open(args[0]).convert('RGB')); L=levels(a,'--link' in sys.argv)
    o,g=apply(a,L); print("black level R=%d G=%d B=%d  gain R=%.3f G=%.3f B=%.3f"%(*L,*(g/4096)))
    Image.fromarray(o).save(args[1])
    if len(args)>2: open(args[2],'w').write(''.join('%02X%02X%02X\n'%tuple(p) for p in a.reshape(-1,3)))
