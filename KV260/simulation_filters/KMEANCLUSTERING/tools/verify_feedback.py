"""Verify the supplied three PIC1 sequences and all feedback bus writes."""
import subprocess,re,csv,tempfile
from reference_grade import build_grade
from pathlib import Path
from PIL import Image
import numpy as np
work=tempfile.TemporaryDirectory()
binary=build_grade(Path(work.name))
src=np.array(Image.open('images/PIC1_reference_balanced_2048x1152.bmp'))
H,W,_=src.shape
out=Path('results/feedback')
records=[]
def graded(a):
 return np.frombuffer(subprocess.run([str(binary),str(W)],input=a.tobytes(),stdout=subprocess.PIPE,check=True).stdout,np.uint8).reshape(H,W,3)
warm=np.clip(src.astype(int)+[36,12,0],0,255).astype(np.uint8)
grade=[graded(src),graded(warm)]
for mode in ['portrait','rank','resize']:
 with (out/'lut_writes.csv').open() as stream: trace=list(csv.DictReader(stream))
 ranked=mode=='rank'
 if ranked: ref=np.array([[245,238,220],[210,145,95],[135,82,55],[62,38,28],[14,8,6]])
 else:ref=np.array([[int(c) for c in row] for row in re.findall(r'\d+ => \((\d+),(\d+),(\d+)\)',Path('rtl/shared/feedback_profiles.vhd').read_text())])
 anchor=ref.copy();active=ref.copy();valid=np.ones(len(ref),bool);prev=None
 for f in range(3):
  a=([src,warm] if ranked else grade)[min(1,f)].reshape(-1,3)
  if ranked:
   order=np.argsort(-a.astype(np.int16),axis=1,kind='stable'); a=np.take_along_axis(a,order,axis=1)
  packed=a[:,0].astype('i4')*65536+a[:,1].astype('i4')*256+a[:,2]
  u,inv=np.unique(packed,return_inverse=True)
  colors=(u[:,None]>>[16,8,0])&255
  ds=((colors[:,None,:]-active[None,:,:])**2).sum(2)
  k=ds.argmin(1); ids=k[inv]; err=ds[np.arange(len(u)),k][inv]
  pixels=active[ids].astype(np.uint8)
  if ranked: pixels=np.take_along_axis(pixels,np.argsort(order,axis=1),axis=1)
  actual=np.array(Image.open(out/f'PIC1_{mode}_frame{f+1}.bmp')).reshape(-1,3)
  assert np.array_equal(actual,pixels),(mode,f,'RGB')
  n=np.bincount(ids,minlength=len(ref))
  sums=np.array([np.bincount(ids,weights=c,minlength=len(ref)) for c in a.T]).T.astype(int)
  mean=(sums+n[:,None]//2)//np.maximum(1,n[:,None])
  delta=(mean+anchor+1)//2-active
  new=np.clip(active+np.sign(delta)*((abs(delta)+4)//8),np.maximum(0,anchor-12),np.minimum(255,anchor+12))
  new[n<max(1,W*H//65536)]=active[n<max(1,W*H//65536)]
  cut=(err>48**2).sum()>W*H//2
  event='hold budget'
  if cut: new=ref.copy();anchor=ref.copy();valid[:]=True;event='cut'
  elif mode=='resize':
   budget=len(ref)-(f==0)
   take=np.flatnonzero(valid)
   if len(take)>budget:
    def cost(i,j):
     return int(n[i])*int(n[j])*int(((mean[i]-mean[j])**2).sum())*256//max(1,int(n[i]+n[j]))
    _,i,j=min((cost(i,j),i,j) for i in take for j in take if j>i)
    if n[i]+n[j]:
     new[i]=(n[i]*new[i]+n[j]*new[j]+(n[i]+n[j])//2)//(n[i]+n[j]);anchor[i]=new[i]
    valid[j]=False;event=f'merge {i+1},{j+1}'
   elif len(take)<budget:
    energy=np.bincount(ids,weights=err,minlength=len(ref))
    for i in sorted(take,key=lambda k:-energy[k]):
     pts=a[ids==i].astype(int)
     if len(pts)>1:
      first=pts[0];d=((pts-first)**2).sum(1);far=pts[d.argmax()]
      if d.max()>0:
       j=np.flatnonzero(~valid)[0];valid[j]=True
       new[i]=first;new[j]=far;anchor[i]=first;anchor[j]=far
       event=f'split {i+1}->{j+1}';break
   new[~valid]=new[0]
  traces=np.array([list(bytes.fromhex(r['centroid_lut_in_hex'])) for r in trace if r['mode']==mode and int(r['measured_frame'])==f+1])
  assert np.array_equal(np.repeat(new,6,axis=0) if ranked else new,traces),(mode,f,'writes')
  change=int(np.any(prev!=actual,axis=1).sum()) if prev is not None else 0
  records.append((mode,f+1,len(np.unique(active,axis=0)),len(np.unique(actual,axis=0)),int(np.any(active!=new,axis=1).sum()),change,event))
  active=new;prev=actual
with (out/'verification.csv').open('w') as fp:
 w=csv.writer(fp);w.writerow(['mode','frame','active_distinct_bands','rendered_RGB_colors','bands_changed_for_next_frame','pixels_different_from_prior_frame','update']);w.writerows(records)
for row in records:print(row)
