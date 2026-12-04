"""Filter12 raster-level portrait emulator and cleanup experiments. References used only for scoring."""
import argparse,csv,sys,re
from pathlib import Path
import numpy as np
from PIL import Image
from numba import njit
@njit(cache=True)
def classify(f,nodes,root,t0,t1,t2,palette):
    out=np.empty(len(f),np.int32)
    for i in range(len(f)):
        n=root
        while n>=0:
            k,t,a,b=nodes[n]; n=a if f[i,k]<=t else b
        p=-n-1
        for table in (t0,t1,t2):
            if p&32768: break
            v=table[p]; k=v>>45; t=(v>>32)&8191
            if t>=4096:t-=8192
            p=(v>>16)&65535 if f[i,k]<=t else v&65535
        if not p&32768: raise ValueError('nonterminal')
        out[i]=palette[p&16383]
    return out

def load_mapper(rtl,names):
    s=(rtl/'matte_portrait.sv').read_text(); nodes=[]; named={}; tests={}
    assert re.findall(r"assign descriptors\[\d+ \+: 13\] = 13'\((\w+)\);",s)==list(names)
    def cond(q):
        f,neg,t=re.fullmatch(r"(\w+) <= (-?)\d+'s?d(\d+)",q).groups(); return names.index(f),int(t)*(-1 if neg else 1)
    def ref(v): return -int(v.split("'d")[1])-1 if "'d" in v else named[v.removesuffix('_q')]
    for line in s.splitlines():
        m=re.search(r'(test_\d+_q) <= \((.*?)\);',line)
        if m: tests[m[1]]=cond(m[2])
        m=re.search(r"wire \[\d+:0\] (subtree_\d+|upper_\d+) = (.*?) \? (\S+) : (\S+);",line)
        if m:
            name,q,a,b=m.groups(); k,t=cond(q[1:-1]) if q.startswith('(') else tests[q]; named[name]=len(nodes); nodes.append((k,t,ref(a),ref(b)))
    a,b=re.search(r'index = low_key_q \? (\S+) : (\S+);',s).groups()
    def mem(name): return np.array([int(x,16) for x in (rtl/f'matte_portrait_{name}.mem').read_text().split()],np.int64)
    return np.array(nodes,np.int32),(ref(a),ref(b)),[mem('table_'+str(i)) for i in range(3)],mem('colors')

def map_image(source,cal,mapper,low,gate=20,shift=3):
    if (gate,shift)==(20,3):den=cal.denoise(source)
    else:
        den=source.astype(np.int16)
        for axis in (1,0):
            scan=np.swapaxes(den,0,axis)
            for i in range(1,len(scan)):
                prev=scan[i-1]; delta=scan[i]-prev; mag=np.abs(delta)
                scan[i]=np.where(np.max(mag,axis=-1,keepdims=True)<=gate,prev+np.sign(delta)*((mag+(1<<shift)-1)>>shift),scan[i])
        den=den.astype(np.uint8)
    fine=cal.local_frame(den); coarse=cal.broad_color(fine); bounds=cal.scene_exposure(fine)
    h,w=den.shape[:2]; out=np.empty((h,w),np.int32); nodes,roots,tables,palette=mapper
    for y in range(0,h,32):
        rows,cols=np.indices((min(32,h-y),w)); rows=rows.ravel()+y; cols=cols.ravel()
        g,m,e=cal.neighborhood_features(den,fine,rows,cols)
        f=np.column_stack((cal.mapping_features(g,coarse[rows,cols//8],m,e),cal.exposure_features(g,bounds[rows])))
        out[y:y+min(32,h-y)]=classify(f,nodes,roots[0 if low else 1],*tables,palette).reshape(-1,w)
    return out
@njit(cache=True)
def light(p):return (p>>16)+2*((p>>8)&255)+(p&255)
@njit(cache=True)
def med(a,n):
    c=n//2; key=np.empty(n,np.int32)
    for i in range(n):key[i]=light(a[i])*8+i
    for i in range(1,n):
        v=key[i]; j=i-1
        while j>=0 and key[j]>v:key[j+1]=key[j];j-=1
        key[j+1]=v
    k=key[c]//8
    if light(a[c])==k:return a[c]
    if n==3:return a[0] if light(a[0])==k else a[2]
    return a[key[c]%8]
@njit(cache=True)
def band(img,spacing,threshold=-1):
    h,w=img.shape;out=np.empty_like(img);row=np.empty(5,np.int32);col=np.empty(5,np.int32)
    for y in range(h):
        for x in range(w):
            if threshold>=0:
                lo=1020;hi=0
                for dy in range(-1,2):
                    for dx in range(-1,2):
                        v=light(img[min(h-1,max(0,y+dy)),min(w-1,max(0,x+dx))]);lo=min(lo,v);hi=max(hi,v)
                if hi-lo>=threshold*4:out[y,x]=img[y,x];continue
            for j in range(5):
                for i in range(5):row[i]=img[min(h-1,max(0,y+(j-2)*spacing)),min(w-1,max(0,x+(i-2)*spacing))]
                col[j]=med(row,5)
            out[y,x]=med(col,5)
    return out
@njit(cache=True)
def vote(img,minimum=4):
    h,w=img.shape;out=np.empty_like(img);a=np.empty(9,np.int32);row=np.empty(3,np.int32)
    for y in range(h):
        for x in range(w):
            for i in range(9):a[i]=img[min(h-1,max(0,y+i//3-1)),min(w-1,max(0,x+i%3-1))]
            best=-1;winner=0;count=0
            for i in range(9):
                n=0
                for j in range(9):n+=a[i]==a[j]
                score=4*n+(2 if i==4 else i%2)
                if score>best:best=score;winner=i;count=n
            if count>=minimum:out[y,x]=a[winner]
            else:
                for j in range(3):row[j]=med(a[j*3:j*3+3],3)
                out[y,x]=med(row,3)
    return out

def rgb(p):return np.stack((p>>16,(p>>8)&255,p&255),axis=-1).astype(np.uint8)
def score(a,b):
    d=a.astype(np.int16)-b.astype(np.int16);ad=np.abs(d);mse=np.mean(d.astype(np.float32)**2,dtype=np.float64)
    return dict(exact_pct=100*np.mean(np.all(d==0,axis=-1)),mae=ad.mean(),psnr=10*np.log10(65025/mse) if mse else float('inf'),within3_pct=100*np.mean(np.max(ad,axis=-1)<=3))
def main():
    p=argparse.ArgumentParser();p.add_argument('project',type=Path);p.add_argument('--pics',nargs='+',type=int,default=list(range(1,11)));p.add_argument('--out',type=Path,default=Path('research_results'));p.add_argument('--denoise',action='store_true');p.add_argument('--save-images',action='store_true');p.add_argument('--candidate-only',action='store_true',help='Run only baseline score and selected spacing-2 model');p.add_argument('--candidate-results',type=Path,help='Optional directory of fresh candidate RTL BMPs to compare with the model');a=p.parse_args()
    sys.path.insert(0,str(a.project/'calibration'));import fit_portrait as cal
    mapper=load_mapper(a.project/'rtl',cal.ALL_FEATURES);a.out.mkdir(parents=True,exist_ok=True)
    fields=['pic','variant','exact_pct','mae','psnr','within3_pct','exact_vs_saved_pct','mae_vs_saved']
    with (a.out/'scorecard.csv').open('w',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=fields);writer.writeheader()
        for n in a.pics:
            if not 1<=n<=10:raise ValueError('Portraits only')
            source,target=cal.read_pair(a.project/'images',a.project/'reference',n);saved=np.array(Image.open(a.project/'results'/f'PIC{n}_filtered.bmp').convert('RGB'))
            def record(name,im):
                v=score(im,target);sv=score(im,saved);writer.writerow(dict(pic=n,variant=name,**v,exact_vs_saved_pct=sv['exact_pct'],mae_vs_saved=sv['mae']));f.flush();print(n,name,round(v['mae'],5),round(v['exact_pct'],4),round(sv['exact_pct'],4),flush=True)
                if a.save_images:Image.fromarray(im).save(a.out/f'PIC{n}_{name}.png')
            record('saved_rtl',saved);mapped=map_image(source,cal,mapper,n==1)
            if a.candidate_only:
                candidate=rgb(vote(band(mapped,2)));record('band_spacing_2',candidate)
                if a.candidate_results:
                    captured=np.array(Image.open(a.candidate_results/f'PIC{n}_filtered.bmp').convert('RGB')); record('candidate_rtl',captured); cmp=score(candidate,captured); print(f'PIC{n} candidate Python vs candidate RTL: {cmp}',flush=True)
                    if cmp['exact_pct']!=100:raise SystemExit(2)
                continue
            baseline=band(mapped,3)
            for name,img in [('model_baseline',vote(baseline)),('band_spacing_2',vote(band(mapped,2))),('band_spacing_1',vote(band(mapped,1))),('band_bypass',vote(mapped)),('adaptive_band_24',vote(band(mapped,3,24))),('vote_bypass',baseline)]:record(name,rgb(img))
            if a.denoise:record('gate12_shift2',rgb(vote(band(map_image(source,cal,mapper,n==1,12,2),3))))
if __name__=='__main__':main()
