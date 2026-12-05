"""Bit-accurate reference model of rgb_colour_balance.sv (single-frame estimate)."""
import sys, numpy as np
from PIL import Image
GF, DARK, CLIP, GSH, MINSH = 12, 16, 250, 2, 5
GMIN, GMAX = 0x0800, 0x4000
def gains(a):
    a = a.reshape(-1,3).astype(np.int64); mx=a.max(1); mn=a.min(1)
    v=(mx>=DARK)&(mx<CLIP); g=v&((mx-mn)<=(mx>>GSH))
    use = g.sum()>0 and g.sum()>=(v.sum()>>MINSH); s=a[g if use else v].sum(0)
    if not s.all():
        return 1<<GF, 1<<GF, 1<<GF, use
    q=lambda d: int(np.clip((int(s[1])<<GF)//int(d),GMIN,GMAX)) if d else 1<<GF
    return q(s[0]), 1<<GF, q(s[2]), use
def apply(a,gr,gg,gb):
    p=a.astype(np.int64)*np.array([gr,gg,gb]); return np.clip((p+(1<<(GF-1)))>>GF,0,255).astype(np.uint8)
if __name__=="__main__":
    a=np.asarray(Image.open(sys.argv[1]).convert('RGB')); gr,gg,gb,u=gains(a)
    print(f"gain R={gr/4096:.3f} G={gg/4096:.3f} B={gb/4096:.3f} gray_pixels_used={u}")
    Image.fromarray(apply(a,gr,gg,gb)).save(sys.argv[2])
    if len(sys.argv)>3: open(sys.argv[3],'w').write(''.join('%02X%02X%02X\n'%tuple(p) for p in a.reshape(-1,3)))
