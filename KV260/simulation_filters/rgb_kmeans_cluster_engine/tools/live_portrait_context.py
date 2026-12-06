"""Filter 27 spatial features on the balanced stream, and the live RTL scoreboard."""
from pathlib import Path
import re
import numpy as np

MODEL = Path(__file__).resolve().parents[1]/'rtl/matte/rgb_live_portrait_table.vhd'


def descriptors(raw, width, history=None):
    rgb = np.frombuffer(raw,np.uint8).reshape(-1,width,3).astype(np.int16)
    height = len(rgb)
    # The streaming implementation replicates the first row and column.
    if history is None:
        padded = np.pad(rgb, ((4,0),(4,0),(0,0)),mode='edge')
    else:
        prior = history.get('camera')
        if prior is None:
            prior = np.repeat(rgb[:1], 4, axis=0)
        extended = np.concatenate((prior, rgb))
        history['camera'] = extended[-4:].copy()
        padded = np.pad(extended, ((0,0),(4,0),(0,0)),mode='edge')
    fine = sum(padded[i:i+height,j:j+width] for i in range(5) for j in range(5))
    fine = (fine+12)//25
    def context(horizontal, vertical):
        samples = fine[:,::8]*64
        for x in range(1,samples.shape[1]):
            left = samples[:,x-1]
            samples[:,x] = left+(samples[:,x]-left+horizontal//2)//horizontal
        key = (horizontal, vertical)
        if history is not None and key in history:
            above = history[key]
            samples[0] = above+(samples[0]-above+vertical//2)//vertical
        for y in range(1,height):
            above = samples[y-1]
            samples[y] = above+(samples[y]-above+vertical//2)//vertical
        if history is not None:
            history[key] = samples[-1].copy()
        return ((samples+32)//64).repeat(8,axis=1)[:,:width]
    broad = context(32,256)
    medium = context(4,16)
    r,g,b = fine.transpose(2,0,1)
    br,bg,bb = broad.transpose(2,0,1)
    y = (r+2*g+b)//4
    by = (br+2*bg+bb)//4
    return np.stack((r,g,b,r-g,g-b,y,br,bg,bb,br-bg,bg-bb,y-by,
                     (rgb[:,:,0]+2*rgb[:,:,1]+rgb[:,:,2])//4-y,
                     medium[:,:,0],medium[:,:,1],medium[:,:,2],
                     medium[:,:,0]-medium[:,:,1],medium[:,:,1]-medium[:,:,2]),axis=-1).astype(np.int16)


def reconstruct(colors):
    height,width=colors.shape[:2]
    if height<3 or width<3:
        return colors
    words = colors[:,:,0]*65536+colors[:,:,1]*256+colors[:,:,2]
    taps = [words[i:i+height-2,j:j+width-2] for i in range(3) for j in range(3)]
    center=colors[2:,2:]
    result=colors.copy()
    for i,candidate in enumerate(taps[:8]):
        count=sum((candidate==tap).astype(np.uint8) for tap in taps)
        row,col=divmod(i,3)
        color=colors[row:row+height-2,col:col+width-2]
        accept=(count>=5)&(np.abs(color-center).max(axis=2)<=64)
        result[2:,2:][accept]=color[accept]
    return result


def queries(raw,width,history=None,*,return_context=False):
    from .check_live_matte import color_families
    nodes=np.array([tuple(map(int,m)) for m in re.findall(
        r'^\s*\((\d+),(-?\d+),(\d+),(\d+),(\d+)\)',MODEL.read_text(),re.M)])
    x=descriptors(raw,width,history).reshape(-1,18)
    # Walk a strip at a time so a full-HD frame does not require twelve
    # full-frame batches of node records and RGB feature indices.
    word = np.empty(len(x), dtype=np.int32)
    for start in range(0, len(x), 65536):
        block = x[start:start+65536]
        index = np.zeros(len(block), dtype=np.int32)
        rows = np.arange(len(block))
        for _ in range(12):
            feature, cut, left, right, _ = nodes[index].T
            index = np.where(block[rows, feature] <= cut, left, right)
        word[start:start+len(block)] = nodes[index, 4]
    if return_context:
        context = np.column_stack((x[:,5], (x[:,13]+2*x[:,14]+x[:,15])//4,
                                   (x[:,6]+2*x[:,7]+x[:,8])//4, x[:,16], x[:,9], x[:,10]))
    del x
    rgb=np.column_stack((word>>16,(word>>8)&255,word&255)).astype(np.int32)
    block = rgb.reshape(-1,width,3)
    if history is None:
        rgb = reconstruct(block).reshape(-1,3)
    else:
        prior = history.get('leaves', block[:0])
        extended = np.concatenate((prior, block))
        history['leaves'] = extended[-2:].copy()
        rgb = reconstruct(extended)[len(prior):].reshape(-1,3)
    family=color_families(rgb)
    r,g,b=rgb.T
    skin=(r-g>=8)&(g-b>=1)&(g-b<=r-g+10)&(r-b>=21)&(r-g<=95)
    family[skin]=0
    if return_context:
        return rgb, family, context
    return rgb,family
