"""Bit-accurate reference model of rgb_bad_pixel_correction_noise_reduction.sv
usage: python rgb_bad_pixel_correction_noise_reduction_model.py in.bmp out.png [in.hex]
       [--dpc_th=40] [--nr_th=12] [--strength=16]"""
import sys, numpy as np
from PIL import Image
RECIP={2:2048,3:1365,4:1024,5:819,6:683,7:585,8:512,9:455,10:410}
def run(a, dpc_th=40, nr_th=12, strength=16, dpc=True, nr=True, joint_rgb=False):
    # Process a strip at a time so full-resolution simulation does not
    # require eight full RGB neighbour arrays plus their arithmetic temporaries.
    height, width = a.shape[:2]
    padded = np.pad(a, ((1,1),(1,1),(0,0)), mode="edge")
    reciprocals = np.array([0, 0] + [RECIP[i] for i in range(2, 11)], np.int32)
    out = np.empty_like(a)
    nbad = 0
    for y in range(0, height, 32):
        end = min(height, y+32)
        center = a[y:end].astype(np.int16)
        neighbors = np.stack([padded[y+dy:end+dy, dx:dx+width]
                              for dy in range(3) for dx in range(3)
                              if (dy,dx) != (1,1)]).astype(np.int16)
        if dpc:
            high, low = neighbors.max(0), neighbors.min(0)
            hot, dead = center > high + dpc_th, center < low - dpc_th
            nbad += int(np.any(hot | dead, axis=2).sum())
            center = np.where(hot, high, np.where(dead, low, center))
        if nr:
            include = np.abs(neighbors - center) <= nr_th
            if joint_rgb:
                include = include.all(axis=3, keepdims=True)
            total = (neighbors * include).sum(0, dtype=np.int32) + 2 * center
            count = 2 + include.sum(0)
            avg = (total * reciprocals[count] + 2048) >> 12
            center = center + (((avg-center)*strength) >> 4)
        out[y:end] = center
    return out, nbad
if __name__=="__main__":
    kw={k[2:].split('=')[0]:int(k.split('=')[1]) for k in sys.argv if k.startswith('--')}
    args=[x for x in sys.argv[1:] if not x.startswith('--')]
    a=np.asarray(Image.open(args[0]).convert('RGB'))
    o,nbad=run(a,**kw); print("corrected bad pixels:",nbad); Image.fromarray(o).save(args[1])
    if len(args)>2: open(args[2],'w').write(''.join('%02X%02X%02X\n'%tuple(p) for p in a.reshape(-1,3)))
