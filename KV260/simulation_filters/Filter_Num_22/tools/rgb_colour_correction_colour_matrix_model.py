"""Bit-accurate model of rgb_colour_correction_colour_matrix.sv + CCM calibration.

Apply:      python rgb_colour_correction_colour_matrix_model.py apply in.bmp out.png [--ccm=default|identity|file.txt] [in.hex]
Calibrate:  python rgb_colour_correction_colour_matrix_model.py fit measured.csv reference.csv
            (CSV rows: R,G,B per colour-chart patch, 8-bit, same patch order;
             measured = camera after black level + white balance, reference = true patch colours)
            Prints Q5.10 coefficients (rows forced to sum to 1.0) for cfg_c[0..8].
"""
import sys, numpy as np
CF = 10
DEFAULT = [1536,-358,-154, -256,1485,-205, -102,-461,1587]
IDENT   = [1024,0,0, 0,1024,0, 0,0,1024]
def apply(a, c, o=(0,0,0)):
    M = np.array(c, np.int64).reshape(3,3); x = a.reshape(-1,3).astype(np.int64)
    s = x @ M.T + (np.array(o, np.int64) << CF) + (1 << (CF-1))
    t = s >> CF; clips = int(((t < 0) | (t > 255)).sum())
    return np.clip(t, 0, 255).astype(np.uint8).reshape(a.shape), clips
def srgb_to_lin(v): v = v/255.0; return np.where(v <= 0.04045, v/12.92, ((v+0.055)/1.055)**2.4)
def fit(meas, ref):
    """Least squares with each row constrained to sum 1 (white preserved)."""
    X, Y = np.asarray(meas, float), np.asarray(ref, float)
    M = np.zeros((3,3))
    for r in range(3):
        # y - x2 = a0 (x0 - x2) + a1 (x1 - x2),  a2 = 1 - a0 - a1
        A = np.stack([X[:,0]-X[:,2], X[:,1]-X[:,2]], 1); b = Y[:,r]-X[:,2]
        a0, a1 = np.linalg.lstsq(A, b, rcond=None)[0]; M[r] = [a0, a1, 1-a0-a1]
    q = np.round(M * (1 << CF)).astype(int)
    for r in range(3): q[r, r] += (1 << CF) - q[r].sum()      # exact row sum after rounding
    return q.flatten().tolist(), M
if __name__ == "__main__":
    from PIL import Image
    if sys.argv[1] == "fit":
        meas = np.loadtxt(sys.argv[2], delimiter=','); ref = np.loadtxt(sys.argv[3], delimiter=',')
        q, M = fit(meas, ref); print("float matrix:\n", np.round(M, 4)); print("cfg_c (Q5.10):", q)
        err = np.abs(apply(meas.astype(np.uint8)[None], q)[0][0].astype(int) - ref).mean()
        print("mean abs error after CCM: %.2f (8-bit units)" % err)
    else:
        opt = {k[2:].split('=')[0]: k.split('=')[1] for k in sys.argv if k.startswith('--')}
        args = [x for x in sys.argv[2:] if not x.startswith('--')]
        sel = opt.get('ccm', 'default')
        c = DEFAULT if sel == 'default' else IDENT if sel == 'identity' else [int(v) for v in open(sel).read().replace(',', ' ').split()]
        a = np.asarray(Image.open(args[0]).convert('RGB')); o, n = apply(a, c)
        print("clipped channel values:", n); Image.fromarray(o).save(args[1])
        if len(args) > 2: open(args[2], 'w').write(''.join('%02X%02X%02X\n' % tuple(p) for p in a.reshape(-1,3)))
