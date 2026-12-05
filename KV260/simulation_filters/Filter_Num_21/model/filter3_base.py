"""Integer raster model of Filter_Num_3, profile 3, including the saturation guard.

The quadrant surface / ring / grade equations derive from the upstream
Filter_Num_3 tools/check_pixels.py and tools/check_designer.py. The model
incorporates the pinned RTL's neutral-grid AWB, vibrance and grade revisions.
Input is a decoded uint8 RGB raster. The golden case meters and then
replays the same frame. For live video pass the preceding frame to meter().
"""
import numpy as np


def trunc_div(value, divisor):
    """VHDL integer division for a positive divisor, including negative values."""
    return np.sign(value) * (np.abs(value) // divisor)


def meter(frame):
    """Return the gains and lift to apply to the next frame."""
    grid = np.asarray(frame, dtype=np.int32)[::8, ::8].reshape(-1, 3)
    means = (grid.sum(axis=0, dtype=np.int64) + len(grid)//2)//len(grid)
    level = int(luma(means))
    denominator = 33 + max(0, level-70)
    base = max(64, (256*33 + denominator//2)//denominator)
    maximum = grid.max(axis=1)
    gray = (maximum <= 235) & (luma(grid) >= 24) & (maximum - grid.min(axis=1) <= 48)
    gray_sums = grid[gray].sum(axis=0, dtype=np.int64)
    wb = np.full(3, 256, dtype=np.int32)
    if gray.sum() >= max(1, len(grid)//64):
        for channel in (0, 2):
            if gray_sums[channel]:
                ratio = min(1023, 256*gray_sums[1]//gray_sums[channel])
                wb[channel] = np.clip(256 + trunc_div(3*(ratio-256),4),205,358)
    return (base*wb+128)//256, (256-base+5)//10


def condition_input(pixels, settings):
    gains, lift = settings
    source = np.asarray(pixels, dtype=np.int32)
    toe = np.maximum(0, lift - (luma(source)+4)//8)
    return np.minimum(255, (source*gains+128)//256 + toe[...,None]).astype(np.int16)


def luma(rgb):
    return (5 * rgb[..., 0] + 9 * rgb[..., 1] + 2 * rgb[..., 2] + 8) // 16


def surface(frame, step, tolerance):
    h, w, _ = frame.shape
    padded = np.pad(frame, ((2 * step, 2 * step), (2 * step, 2 * step), (0, 0)), mode="edge")
    luminance = luma(padded)
    output = np.empty_like(frame)
    # Process stripes so memory consumption does not scale with 25 full images.
    for top in range(0, h, 96):
        bottom = min(h, top + 96)
        center = frame[top:bottom]
        colors, scores = [], []
        for row, col in ((0, 0), (0, 2), (2, 0), (2, 2)):
            total = np.zeros_like(center)
            lo = np.full(center.shape[:2], 255, dtype=frame.dtype)
            hi = np.zeros_like(lo)
            for y in range(row, row + 3):
                for x in range(col, col + 3):
                    ys = slice(top + y * step, bottom + y * step)
                    xs = slice(x * step, w + x * step)
                    total += padded[ys, xs]
                    np.minimum(lo, luminance[ys, xs], out=lo)
                    np.maximum(hi, luminance[ys, xs], out=hi)
            color = (total + 4) // 9
            colors.append(color)
            scores.append(2 * (hi - lo) + 3 * np.abs(color - center).max(axis=-1))
        colors = np.stack(colors, axis=2)
        scores = np.stack(scores, axis=2)
        best = scores.argmin(axis=2)
        best_color = np.take_along_axis(colors, best[..., None, None], axis=2)[:, :, 0, :]
        keep = scores <= scores.min(axis=2, keepdims=True) + tolerance
        mean = (np.where(keep[..., None], colors, best_color[:, :, None, :]).sum(axis=2) + 2) // 4
        outlier = np.abs(mean - center).max(axis=-1) > 24
        output[top:bottom] = np.where(outlier[..., None], (mean + center + 1) // 2,
                                      (7 * mean + center + 4) // 8)
    return output


def render(frame, step, chroma_q8):
    colors = frame.astype(np.int32)
    y = luma(colors)
    h, w = y.shape
    pad = np.pad(y, 2 * step, mode="edge")

    def at(dy, dx):
        start_y = (2 + dy) * step
        start_x = (2 + dx) * step
        return pad[start_y:start_y + h, start_x:start_x + w]

    gx = at(-1, 1) + 2 * at(0, 1) + at(1, 1) - at(-1, -1) - 2 * at(0, -1) - at(1, -1)
    gy = at(1, -1) + 2 * at(1, 0) + at(1, 1) - at(-1, -1) - 2 * at(-1, 0) - at(-1, 1)
    surround = sum(at(dy, dx) for dy, dx in ((-1, 0), (0, -1), (0, 1), (1, 0),
                                               (-2, 0), (0, -2), (0, 2), (2, 0)))
    dark = (surround + 4) // 8 - y
    grad = (np.abs(gx) + np.abs(gy)) // 4
    ink = np.where(dark > 1, np.minimum(12, np.maximum(0, grad - 5) // 4 + dark // 4), 0)
    pairs = [(at(0, -2), at(0, 2)), (at(-2, 0), at(2, 0)),
             (at(-2, -2), at(2, 2)), (at(-2, 2), at(2, -2))]
    dark_ridge = np.maximum.reduce([np.minimum(a, b) for a, b in pairs]) - y
    light_ridge = y - np.minimum.reduce([np.maximum(a, b) for a, b in pairs])
    ink = np.maximum(ink, np.minimum(42, 3 * np.maximum(0, dark_ridge - 2) // 2))
    highlight = np.minimum(14, 3 * np.maximum(0, light_ridge - 3) // 4)
    anchors = np.array([0, 56, 81, 104, 122, 137, 149, 158, 168, 180, 191, 201,
                        212, 223, 234, 245, 256], dtype=np.int32)
    lo = y // 16
    continuous = np.minimum(255, anchors[lo] + ((y % 16) * (anchors[lo + 1] - anchors[lo]) + 8) // 16)
    snapped = np.minimum(255, 8 * ((continuous + 4) // 8))
    target = np.clip((3 * continuous + snapped + 2) // 4 - ink + highlight, 0, 255)
    minimum = colors.min(axis=-1)
    span = colors.max(axis=-1) - minimum
    excess = chroma_q8 - 256
    boost = np.select(
        [span < 6, span < 30, span <= 96],
        [0, (excess*(span-6)+12)//24, excess],
        default=np.maximum(excess//4, excess - (3*excess*(span-96)+256)//512))
    red, green, blue = np.moveaxis(colors, -1, 0)
    warm = (red > blue) & (red >= green) & (green >= blue)
    gain = 256 + np.where(warm, boost//2, boost)
    relative = ((colors - minimum[..., None]) * gain[..., None] + 128) // 256
    # The upstream register is 8 bits. Saturate overshooting high-chroma
    # inputs before computing the common offset, just as the guarded RTL does.
    relative = np.minimum(relative, 255)
    offset = np.clip(target - luma(relative), 0, 255 - relative.max(axis=-1))
    return (relative + offset[..., None]).astype(np.uint8)


def finish(frame):
    h, w, _ = frame.shape
    padded = np.pad(frame.astype(np.int16), ((2, 2), (2, 2), (0, 0)), mode="edge")
    weights = (1, 4, 6, 4, 1)
    output = np.empty_like(frame)
    for top in range(0, h, 96):
        bottom = min(top + 96, h)
        center = padded[top + 2:bottom + 2, 2:w + 2]
        total = np.zeros(center.shape, dtype=np.int32)
        for y, wy in enumerate(weights):
            for x, wx in enumerate(weights):
                sample = padded[top + y:bottom + y, x:x + w]
                strong = np.abs(sample - center).max(axis=-1) > 28
                accepted = np.where(strong[..., None], (sample + center + 1) // 2, sample)
                total += wy * wx * accepted
        output[top:bottom] = (total + 128) // 256
    return output


def camera_filter(pixels, medium=3, coarse=6, contour=6, chroma_q8=384):
    """Evaluate the three surface passes, tone and contour at native coordinates."""
    pixels = pixels.astype(np.int16, copy=False)
    for step, tol in ((1, 20), (medium, 14), (coarse, 10)):
        pixels = surface(pixels, step, tol)
    return finish(render(pixels, contour, chroma_q8))


ANCHOR = np.array([-39, -27, -16, -3, 12, 33, 52, 86, 120, 152, 167, 177, 189, 202, 215, 229, 242], dtype=np.int32)
WEIGHT = np.array([
    [-19, -42, -35, 130, 149, 68, 58, 43, -52, -34, 36, 73, 40, -71, 70, 75, 38, -9, -38, 42, -40],
    [-166, -101, -48, 153, 39, 67, 63, 58, -65, -32, 75, 72, 46, -78, 57, 80, 16, -10, -41, 35, -33],
    [787, -110, -146, 122, -7, 99, 19, -9, -43, -18, 69, 56, 38, -68, 62, 64, 4, -11, -18, 18, -18]
], dtype=np.int32)


def ring(frame, spacing):
    r, g, b = np.moveaxis(frame.astype(np.int16), -1, 0)
    y = (5*r + 9*g + 2*b + 8)//16
    h, w = y.shape
    pad = np.pad(y, 2*spacing, mode="edge")
    offsets = [(-2,0),(2,0),(0,-2),(0,2),(-1,-1),(1,1),(-1,1),(1,-1)]
    taps = []
    for dy, dx in offsets:
        top, left = (dy+2)*spacing, (dx+2)*spacing
        taps.append(pad[top:top+h,left:left+w])
    return y, taps


def grade(frame):
    y, taps = ring(frame, 8)
    detail = y - (sum(taps)+4)//8
    span = np.maximum.reduce(taps) - np.minimum.reduce(taps)
    pairs = list(zip(taps[::2], taps[1::2]))
    black = np.maximum(0, np.maximum.reduce([np.minimum(a,b) for a,b in pairs])-y)
    white = np.maximum(0, y-np.minimum.reduce([np.maximum(a,b) for a,b in pairs]))
    out = np.empty_like(frame)
    def ramp(x, low, high):
        return np.clip(x-low, 0, high-low)
    for top in range(0, len(frame), 64):
        rows = slice(top,top+64)
        r, g, b = np.moveaxis(frame[rows].astype(np.int32), -1, 0)
        level = y[rows].astype(np.int32)
        u, v = r-g, g-b
        dc, spread = detail[rows], span[rows]
        terms = np.stack((
            np.ones_like(u), u, v, ramp(u,-8,4), ramp(u,4,16), ramp(v,28,48),
            ramp(level-2*v,68,84), ramp(level-2*v,84,104), ramp(level+2*u,72,92),
            ramp(level+2*u,120,152), ramp(v-u,4,16), ramp(level+2*v,68,96),
            ramp(level+2*v,96,128), ramp(level-2*u,72,96), ramp(2*v+u,10,22),
            ramp(u+v,28,48), ramp(level+4*u-2*v,80,100), ramp(dc,-32,0),
            ramp(dc,0,32), ramp(spread,0,24), ramp(spread+u,16,40)), axis=-1)
        k, frac = np.divmod(level, 16)
        base = ((16-frac)*ANCHOR[k]+frac*ANCHOR[k+1]+8)//16
        rgb = np.clip(base[...,None] + (terms @ WEIGHT.T + 32)//64, 0, 255)
        target_y = (5*rgb[...,0]+9*rgb[...,1]+2*rgb[...,2]+8)//16
        neutral = np.minimum.reduce([16-2*abs(u)-abs(v-6), 28-abs(target_y-61), 20-spread])
        shift = ((61-target_y)*np.clip(neutral,0,16)+8)//16
        shift -= np.clip((3*np.maximum(black[rows]-4,0)+1)//2,0,36)
        shift += np.minimum(np.maximum(white[rows]-3,0),np.clip(85-target_y,0,12))
        protection = np.clip(16-2*np.maximum(abs(u),abs(v)),0,16)
        rgb += trunc_div((target_y[...,None]-rgb)*protection[...,None]*3,64)
        toned = target_y+shift
        residual = ((toned+8)//16)*16-toned
        shift += (residual*np.clip(12+u,8,24)+32)//64
        out[rows] = np.clip(rgb+shift[...,None],0,255)
    return out


def outline(frame):
    y, taps = ring(frame, 1)
    hi, lo = np.maximum.reduce(taps), np.minimum.reduce(taps)
    ink = np.minimum(np.clip((hi-y-7)//2,0,24),np.clip((hi+lo-2*y-2)//2,0,24))
    f = frame.astype(np.int16)
    pad = np.pad(f,((1,1),(1,1),(0,0)),mode="edge")
    mean = (4*f+pad[:-2,1:-1]+pad[2:,1:-1]+pad[1:-1,:-2]+pad[1:-1,2:]+4)//8
    return np.clip(mean-ink[...,None],0,255).astype(np.uint8)



def filter_rgb(frame, settings=None):
    """Profile 3 with pre-meter/replay. Supply saved settings for a live stream."""
    if settings is None:
        settings = meter(frame)
    conditioned = condition_input(frame, settings)
    native = camera_filter(conditioned)
    softened = surface(native.astype(np.int16),3,18).astype(np.uint8)
    return outline(grade(softened))
