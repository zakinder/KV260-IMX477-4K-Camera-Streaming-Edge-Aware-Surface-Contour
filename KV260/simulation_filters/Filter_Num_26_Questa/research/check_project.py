"""Validate packaged data and optional mode routing without fabricating RTL evidence."""
import csv,hashlib,json,sys
from pathlib import Path
import numpy as np
from PIL import Image
ROOT=Path(__file__).resolve().parents[1]
def rgb(p):return np.array(Image.open(p).convert('RGB'))
def main():
 records=list(csv.DictReader((ROOT/'research/results/scorecard.csv').open()));lookup={(int(r['pic']),r['mode']):r for r in records};scores=[]
 for n in range(1,13):
  t=rgb(ROOT/'reference'/f'PIC{n}_filtered.jpg');b=rgb(ROOT/'golden'/f'PIC{n}_filtered.png');c=rgb(ROOT/'golden_texture'/f'PIC{n}_filtered.png');assert t.shape==b.shape==c.shape==(1152,2048,3)
  if n>=11:assert np.array_equal(t,b) and np.array_equal(b,c)
  for mode,a in [('baseline',b),('dark_160_256',c)]:
   d=np.abs(a.astype(np.int16)-t.astype(np.int16));exact=int(np.all(d==0,axis=-1).sum());mae=float(d.mean());pct=100*exact/(2048*1152)
   if n<=10:
    row=lookup[n,mode];assert abs(mae-float(row['mae']))<1e-10 and abs(pct-float(row['exact_pct']))<1e-10
   scores.append(dict(pic=n,mode=mode,exact_pixels=exact,exact_pct=pct,mae=mae))
 with (ROOT/'evidence/texture_golden_scorecard.csv').open('w',newline='') as f:w=csv.DictWriter(f,fieldnames=list(scores[0]));w.writeheader();w.writerows(scores)
 print('24 golden rasters verified; no fresh RTL simulation.')
if __name__=='__main__':main()
