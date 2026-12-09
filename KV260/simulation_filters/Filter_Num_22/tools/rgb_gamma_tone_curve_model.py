"""Tone curve generator + bit-accurate model of rgb_gamma_tone_curve.sv

Generate LUT files (256 lines, 2-digit hex) for INIT_FILE or the LUT write port:
  python rgb_gamma_tone_curve_model.py gen            -> writes all presets
Apply a curve to an image:
  python rgb_gamma_tone_curve_model.py apply in.bmp out.png --curve=cartoon [in.hex]

Presets
  identity : out = in
  srgb     : standard sRGB encoding curve (linear -> display)
  gamma    : pure power law, out = 255*(in/255)^(1/G), G = --g (default 2.2)
  scurve   : contrast S-curve around mid grey (--k strength, default 0.6)
  cartoon  : gentle gamma 1.4 (opens shadows) + S-curve 0.5 (punchy mid-tones),
             tuned for colour clustering / cartoon output
"""
import sys, numpy as np
def srgb(x): return np.where(x <= 0.0031308, 12.92*x, 1.055*np.power(x, 1/2.4) - 0.055)
def scurve(x, k):  # smooth S around 0.5, k=0 identity, k=1 smoothstep
    s = x*x*(3-2*x); return (1-k)*x + k*s
def curve(name, g=2.2, k=0.6):
    x = np.arange(256)/255.0
    y = {'identity': x, 'srgb': srgb(x), 'gamma': np.power(x, 1/g),
         'scurve': scurve(x, k), 'cartoon': scurve(np.power(x, 1/1.4), 0.5)}[name]
    return np.clip(np.round(y*255), 0, 255).astype(np.uint8)
def save(lut, fn): open(fn, 'w').write(''.join('%02X\n' % v for v in lut))
if __name__ == "__main__":
    opt = {k[2:].split('=')[0]: k.split('=')[1] for k in sys.argv if k.startswith('--')}
    args = [x for x in sys.argv[2:] if not x.startswith('--')]
    if sys.argv[1] == 'gen':
        for n in ['identity', 'srgb', 'gamma', 'scurve', 'cartoon']:
            save(curve(n, float(opt.get('g', 2.2)), float(opt.get('k', 0.6))), f'gamma_{n}.hex'); print('wrote', f'gamma_{n}.hex')
    else:
        from PIL import Image
        lut = curve(opt.get('curve', 'cartoon'), float(opt.get('g', 2.2)), float(opt.get('k', 0.6)))
        a = np.asarray(Image.open(args[0]).convert('RGB')); Image.fromarray(lut[a]).save(args[1])
        if len(args) > 2: open(args[2], 'w').write(''.join('%02X%02X%02X\n' % tuple(p) for p in a.reshape(-1,3)))
