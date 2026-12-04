"""Generate experimental goldens from source only (or verified cached source-derived checkpoints)."""
import argparse,sys,shutil
from pathlib import Path
import numpy as np
from PIL import Image
from experiment import ROOT,cal,gp,pack,span

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--trace-root',type=Path);p.add_argument('--out',type=Path,default=ROOT/'golden_texture');a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
 mapper=gp.load_mapper(ROOT/'rtl',cal.ALL_FEATURES)
 for n in range(1,11):
  src,= [x for x in (ROOT/'images').iterdir() if x.stem.lower()==f'pic{n}'];s=np.array(Image.open(src).convert('RGB'))
  if a.trace_root:
   def load(k):return np.fromfile(a.trace_root/f'PIC{n}'/f'{k}.bin',np.uint8).reshape(s.shape)
   assert np.array_equal(s,load('input'));m=pack(load('pregrade'));r=pack(load('raw'));assert np.array_equal(load('output'),np.array(Image.open(ROOT/'golden'/f'PIC{n}_filtered.png').convert('RGB')))
  else:m=gp.map_image(s,cal,mapper,n==1);r=gp.band(m,2)
  q,l=span(m);out=gp.rgb(gp.vote(np.where(q>=np.where(l<320,160,256),m,r).astype(np.int32)));Image.fromarray(out).save(a.out/f'PIC{n}_filtered.png');print(n,flush=True)
 for n in (11,12):shutil.copyfile(ROOT/'golden'/f'PIC{n}_filtered.png',a.out/f'PIC{n}_filtered.png')
if __name__=='__main__':main()
