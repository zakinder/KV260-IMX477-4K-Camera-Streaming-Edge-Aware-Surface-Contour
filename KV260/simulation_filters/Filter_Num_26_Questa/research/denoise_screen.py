"""Full raster luma/chroma gate screening, using unmodified classifier."""
import csv,sys,argparse
from pathlib import Path
import numpy as np
from PIL import Image
from experiment import ROOT,cal,gp,denoise

def main():
    p=argparse.ArgumentParser();p.add_argument('--pics',nargs='+',type=int,default=[1,8,10]);p.add_argument('--out',type=Path,default=ROOT/'research'/'denoise_results');a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
    mapper=gp.load_mapper(ROOT/'rtl',cal.ALL_FEATURES);rows=[]
    for n in a.pics:
        s,t=cal.read_pair(ROOT/'images',ROOT/'reference',n)
        b=np.array(Image.open(ROOT/'golden'/f'PIC{n}_filtered.png').convert('RGB'))
        for name in ['baseline','luma_chroma_20_20','luma_chroma_24_24','rgb_gate_24','rgb_gate_28']:
            original=cal.denoise
            if name=='baseline':im=b
            else:
                if name.startswith('luma'):g=int(name.split('_')[-1]);cal.denoise=lambda x:denoise(x,g,g)
                try:im=gp.rgb(gp.vote(gp.band(gp.map_image(s,cal,mapper,n==1,int(name.split('_')[-1]) if name.startswith('rgb') else 20,3),2)))
                finally:cal.denoise=original
            rows.append({'pic':n,'mode':name,**gp.score(im,t)})
            with (a.out/'scorecard.csv').open('w',newline='') as f:w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
            print(rows[-1],flush=True)
if __name__=='__main__':main()
