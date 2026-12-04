"""Offline cleanup experiments; references only used for scoring."""
import argparse,csv,sys
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import maximum_filter,minimum_filter
import golden_portrait as gp
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'calibration'))
import fit_portrait as cal
MODES={'edge_96':(96,96,0),'edge_160':(160,160,0),'dark_96_192':(192,96,320),'dark_160_256':(256,160,320)}
def pack(a):
    a=a.astype(np.int32);return (a[...,0]<<16)|(a[...,1]<<8)|a[...,2]
def span(p):
    l=(p>>16)+2*((p>>8)&255)+(p&255)
    foot=np.zeros((9,9),bool);foot[::2,::2]=True
    return maximum_filter(l,footprint=foot,mode='nearest')-minimum_filter(l,footprint=foot,mode='nearest'),l
def denoise(rgb,yg,cg):
    result=rgb.astype(np.int16)
    for axis in (1,0):
        scan=np.swapaxes(result,0,axis)
        for i in range(1,len(scan)):
            prev=scan[i-1];d=scan[i]-prev;r,g,b=d.T
            close=(np.abs(r+2*g+b)<=4*yg)&(np.abs(r-g)<=cg)&(np.abs(b-g)<=cg)
            scan[i]=np.where(close[:,None],prev+np.sign(d)*((np.abs(d)+7)>>3),scan[i])
    return result.astype(np.uint8)
def main():
    ap=argparse.ArgumentParser();ap.add_argument('--trace-root',type=Path);ap.add_argument('--out',type=Path,default=ROOT/'research'/'results');ap.add_argument('--pics',nargs='+',type=int,default=list(range(1,11)));ap.add_argument('--denoise',action='store_true');a=ap.parse_args();a.out.mkdir(parents=True,exist_ok=True)
    mapper=gp.load_mapper(ROOT/'rtl',cal.ALL_FEATURES);rows=[]
    for n in a.pics:
        src,target=cal.read_pair(ROOT/'images',ROOT/'reference',n)
        if a.trace_root:
            def load(stage):return np.fromfile(a.trace_root/f'PIC{n}'/f'{stage}.bin',np.uint8).reshape(src.shape)
            assert np.array_equal(load('input'),src)
            p=pack(load('pregrade'));raw=pack(load('raw'));base=load('output')
            assert np.array_equal(base,np.array(Image.open(ROOT/'golden'/f'PIC{n}_filtered.png').convert('RGB')))
        else:
            p=gp.map_image(src,cal,mapper,n==1);raw=gp.band(p,2);base=gp.rgb(gp.vote(raw))
        def record(mode,img):
            r={'pic':n,'mode':mode,**gp.score(img,target)};rows.append(r);print(n,mode,round(r['mae'],6),round(r['exact_pct'],5),flush=True)
        record('baseline',base);record('raw_classifier',gp.rgb(p));record('median_only',gp.rgb(raw))
        record('bypass',gp.rgb(gp.vote(p)));record('small',gp.rgb(gp.vote(gp.band(p,1))))
        s,l=span(p)
        for m,(hi,lo,dark) in MODES.items():record(m,gp.rgb(gp.vote(np.where(s>=np.where(l<dark,lo,hi),p,raw).astype(np.int32))))
        if a.denoise:
            original=cal.denoise
            for yg,cg in [(20,20),(24,24)]:
                cal.denoise=lambda x:denoise(x,yg,cg)
                try:q=gp.map_image(src,cal,mapper,n==1)
                finally:cal.denoise=original
                record(f'luma_chroma_{yg}_{cg}',gp.rgb(gp.vote(gp.band(q,2))))
            for g in (24,28):record(f'rgb_gate_{g}',gp.rgb(gp.vote(gp.band(gp.map_image(src,cal,mapper,n==1,g,3),2))))
        with (a.out/'scorecard.csv').open('w',newline='') as f:wr=csv.DictWriter(f,fieldnames=list(rows[0]));wr.writeheader();wr.writerows(rows)
    summary=[]
    for m in sorted(set(r['mode'] for r in rows)):
        for group,ns in [('all',range(1,11)),('calibration',range(1,8)),('selection',[8]),('holdout',[9,10])]:
            rr=[r for r in rows if r['mode']==m and r['pic'] in ns]
            if rr:summary.append({'mode':m,'group':group,'n':len(rr),**{k:float(np.mean([r[k] for r in rr])) for k in ('mae','exact_pct','psnr','within3_pct')}})
    with (a.out/'summary.csv').open('w',newline='') as f:wr=csv.DictWriter(f,fieldnames=list(summary[0]));wr.writeheader();wr.writerows(summary)
if __name__=='__main__':main()
