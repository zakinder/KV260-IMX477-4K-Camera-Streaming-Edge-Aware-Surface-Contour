"""Region-weighted palette-only recalibration; decision ROMs remain frozen.
Fit PIC1-7 using final-color assignments, select on PIC8, report PIC9-10.
This is an approximation to optimizing full post-cleanup output; rescore it.
"""
import argparse,csv,sys
from pathlib import Path
import numpy as np
from PIL import Image
from experiment import ROOT,cal,gp,pack,span

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--trace-root',type=Path);p.add_argument('--out',type=Path,default=ROOT/'research'/'palette_results');a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
 mapper=gp.load_mapper(ROOT/'rtl',cal.ALL_FEATURES);pal=mapper[3].astype(np.int32);order=np.argsort(pal);sp=pal[order];assert len(np.unique(pal))==len(pal)
 def idx(v):
  ix=np.searchsorted(sp,v);assert np.all(sp[ix]==v);return order[ix]
 def source(n):
  s,t=cal.read_pair(ROOT/'images',ROOT/'reference',n)
  if a.trace_root:
   def load(k):return np.fromfile(a.trace_root/f'PIC{n}'/f'{k}.bin',np.uint8).reshape(s.shape)
   assert np.array_equal(s,load('input'));m=pack(load('pregrade'));b=pack(load('output'))
  else:m=gp.map_image(s,cal,mapper,n==1);b=gp.vote(gp.band(m,2))
  return s,t,m,b
 allid=[];ally=[];allw=[]
 for n in range(1,8):
  s,t,m,b=source(n);q,l=span(b);sample=(slice(None,None,3),slice(None,None,3));ss=s[sample].astype(np.int16)
  # Smooth warm-tone proxy, not semantic skin segmentation. Weight 3 vs 1.
  warm=(ss[...,0]>ss[...,1])&(ss[...,1]>=ss[...,2])&(ss[...,0]-ss[...,2]>12)&(q[sample]<32)
  allid.append(idx(b[sample]).ravel());ally.append(pack(t[sample]).ravel());allw.append((1+2*warm).ravel())
 ids=np.concatenate(allid);ys=np.concatenate(ally);weights=np.concatenate(allw);keys=(ids.astype(np.int64)<<24)|ys
 u,inv=np.unique(keys,return_inverse=True);cnt=np.bincount(inv,weights=weights);uid=u>>24;uc=(u&16777215).astype(np.int32)
 # Best weighted mode for each palette entry. Ties retain old color where possible.
 old=(uc==pal[uid]);sort=np.lexsort((uc,~old,-cnt,uid));first=np.r_[True,uid[sort][1:]!=uid[sort][:-1]];best=sort[first];total=np.bincount(ids,weights=weights,minlength=len(pal));oldcnt=np.bincount(uid[old],weights=cnt[old],minlength=len(pal));proposal=pal.copy();eligible=(cnt[best]-oldcnt[uid[best]]>=np.maximum(8,.04*total[uid[best]]))&(total[uid[best]]>=32);proposal[uid[best][eligible]]=uc[best][eligible]
 # Reject changes increasing weighted absolute error on fitting assignments.
 def dist(x,y):return abs((x>>16)-(y>>16))+abs(((x>>8)&255)-((y>>8)&255))+abs((x&255)-(y&255))
 gain=np.bincount(uid,weights=cnt*(dist(pal[uid],uc)-dist(proposal[uid],uc)),minlength=len(pal));proposal[gain<0]=pal[gain<0]
 changes=np.flatnonzero(proposal!=pal);(a.out/'candidate_colors.mem').write_text(''.join(f'{v:06x}\n' for v in proposal));print('changed',len(changes),'samples',len(ids),flush=True)
 with (a.out/'changes.csv').open('w',newline='') as f:
  w=csv.writer(f);w.writerow(['address','old_rgb_hex','new_rgb_hex','weighted_abs_error_reduction']);w.writerows((i,f'{pal[i]:06x}',f'{proposal[i]:06x}',gain[i]) for i in changes)
 rows=[]
 for n in range(1,11):
  s,t,m,b=source(n);pred=gp.rgb(gp.vote(gp.band(proposal[idx(m)],2)))
  for mode,im in [('baseline',gp.rgb(b)),('region_weighted_palette',pred)]:rows.append({'pic':n,'mode':mode,**gp.score(im,t)})
  print(n,rows[-1],flush=True)
  with (a.out/'scorecard.csv').open('w',newline='') as f:w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
  if n in (1,10):Image.fromarray(pred).save(a.out/f'PIC{n}_candidate.png')
if __name__=='__main__':main()
