"""Independent scoreboard for the streaming RTL. Runs after simulation."""
import numpy as np


SEEDS = np.array([
    [99,70,54],[136,98,74],[158,114,85],[185,136,102],[211,156,118],[232,181,144],
    *[[v,v,v] for v in (29,41,54,69,87,106,125,145,165,185,208,226)],
    [126,64,58],[219,131,119],[138,121,60],[222,204,133],[65,117,62],[143,205,133],
    [56,113,119],[126,201,207],[62,72,130],[133,151,216],[116,63,123],[203,135,209]
], dtype=np.int32)


def smooth(raw, width):
    # Causal 2-D recurrence with equal left/up weights and independent edge stops.
    result = bytearray(len(raw))
    for i in range(0, len(raw), 3):
        center = raw[i:i+3]
        left = result[i-3:i] if i % (3*width) else center
        above = result[i-3*width:i-3*width+3] if i >= 3*width else center
        if any(abs(a-b) > 22 for a,b in zip(center,left)):
            left = center
        if any(abs(a-b) > 22 for a,b in zip(center,above)):
            above = center
        result[i:i+3] = bytes((2*c+7*l+7*u+8)//16 for c,l,u in zip(center,left,above))
    return np.frombuffer(result, dtype=np.uint8).reshape(-1,3).astype(np.int32)


def luma(rgb):
    return (rgb[:,0]+2*rgb[:,1]+rgb[:,2])//4


def color_families(rgb):
    r,g,b = rgb.T
    y = luma(rgb)
    rg,gb = r-g,g-b
    # Families are mutually exclusive, with skin and neutrals taking priority.
    red_hue = np.select([2*gb > rg, -2*gb > r-b], [3,7], 2)
    green_hue = np.select([2*(r-b) > gb, 2*(b-r) > -rg], [3,5], 4)
    blue_hue = np.select([2*rg > -gb, -2*rg > b-r], [7,5], 6)
    family = np.select([
        (rg >= np.maximum(7,y//6)) & (gb >= -2) & (gb <= rg+4) & (rg < 88) & (y >= 35),
        np.ptp(rgb,axis=1) <= np.maximum(20,y//4), (r >= g) & (r >= b), g >= b
    ], [0,1,red_hue,green_hue], blue_hue)
    return family


def confidence_masks(rgb):
    r, g, b = rgb.T
    y = luma(rgb)
    rg, gb = r-g, g-b
    warm = (y>=38) & (y<=160) & (rg<=50) & (gb>=4) & (gb<=50)
    pale = (y>=88) & (y<=186) & (rg<=40) & (gb>=4)
    return (
        (warm & (rg>=np.maximum(6,y//10)) & (gb<=2*rg+6),
         warm & (rg>=np.maximum(7,y//9)) & (gb<=2*rg+4)),
        (pale & (rg>=np.maximum(9,y//10)) & (gb<=rg+6),
         pale & (rg>=np.maximum(10,y//9)) & (gb<=rg+4))
    )


def scene_modes(previous):
    samples = np.frombuffer(previous,np.uint8).reshape(-1,3)[::16].astype(np.int32)
    families = color_families(samples)
    skin = families==0
    supporters = np.count_nonzero(skin)
    minimum = max(4,len(samples)//1024)
    (warm,_),(pale,_) = confidence_masks(samples)
    yellow_count = np.count_nonzero(warm & (families==3))
    pale_count = np.count_nonzero(pale & (families==1))
    bright_count = np.count_nonzero(skin & (luma(samples)>=150))
    return (supporters>=minimum and yellow_count>=minimum and yellow_count>supporters//3,
            supporters>=minimum and pale_count>=minimum and pale_count>supporters//32
            and bright_count>supporters//128)


def resolve_skin(rgb, family, width, modes):
    grid = rgb.reshape(-1,width,3)
    left_ok = (np.abs(grid[:,1:]-grid[:,:-1]).max(axis=2)<=10)
    upper_ok = (np.abs(grid[1:]-grid[:-1]).max(axis=2)<=10)
    r, g, b = rgb.T
    y = luma(rgb)
    rg, gb = r-g, g-b
    weak_warm = ((y>=38) & (y<=160) & (rg>=np.maximum(4,y//16)) & (rg<=50)
                 & (gb>=6) & (gb<=np.minimum(50,3*rg+5)) & (rg+gb>=18))
    weak_pale = ((y>=82) & (y<=186) & (rg>=np.maximum(5,y//20)) & (rg<=40)
                 & (gb>=1) & (gb<=rg+6) & (rg+gb>=9))
    fringe_warm = ((y>=38) & (y<=160) & (rg>=3) & (rg<=50)
                   & (gb>=6) & (gb<=np.minimum(50,4*rg+8)) & (rg+gb>=17))
    fringe_pale = ((y>=80) & (y<=186) & (rg>=4) & (rg<=40)
                   & (gb>=0) & (gb<=rg+6) & (rg+gb>=7))
    original = family.copy()
    for active, group, (eligible,core), weak, fringe in zip(
            modes,(3,1),confidence_masks(rgb),(weak_warm,weak_pale),(fringe_warm,fringe_pale)):
        if not active:
            continue
        core = core.reshape(grid.shape[:2])
        def connected(mask):
            result = np.zeros_like(mask)
            result[:,1:] = mask[:,:-1] & left_ok
            result[1:] |= mask[:-1] & upper_ok
            return result
        seeds = (eligible & ((original==0) | (original==group))).reshape(core.shape) & connected(core)
        weak = (weak & (original==group)).reshape(core.shape)
        fringe = (fringe & (original==group)).reshape(core.shape)
        reached = seeds
        for _ in range(23):
            west = np.zeros_like(reached)
            north = np.zeros_like(reached)
            west[:,1:] = reached[:,:-1] & left_ok
            north[1:] = reached[:-1] & upper_ok
            reached = seeds | (weak & (west | north)) | (fringe & west & north)
        family[reached.ravel()] = 0


def features(raw, width, modes=(False,False)):
    rgb = smooth(raw,width)
    family = color_families(rgb)
    if any(modes):
        resolve_skin(rgb,family,width,modes)
    r, g, b = rgb.T
    y = luma(rgb)
    spread = np.clip((r-b)*3//4+10,18,53)
    skin_y = np.select([y < 85,y < 112], [2*y-9,161+(y-85)//8],164+3*(y-112)//4)
    skin = np.column_stack([skin_y+spread,skin_y-spread//6,skin_y-spread])
    neutral_y = np.select([y < 48,y < 108], [y+5,53+(y-48)*5//2],203+(y-108)//8)
    neutral = neutral_y[:,None]+np.trunc((rgb-y[:,None])/4).astype(np.int32)
    accent = rgb+np.minimum(y//2,(255-y)//2)[:,None]
    graded = np.where((family==0)[:,None],skin,np.where((family==1)[:,None],neutral,accent))
    return np.clip(graded,0,255),family


def highlight_queries(raw, width, graded, families, light_neutrals=False):
    """Apply detail only to search queries. Learn the LUT from the base grade."""
    rgb = np.frombuffer(raw, np.uint8).reshape(-1, width, 3).astype(np.int32)
    height = rgb.shape[0]
    if width <= 10 or height <= 4:
        return graded, families
    y = luma(rgb.reshape(-1, 3)).reshape(height, width)
    center = y[4:, 10:]
    # All planes below refer to the same accepted raster position.
    west4, west10 = y[4:, 6:-4], y[4:, :-10]
    upper, upper5, upper10 = y[:-4, 10:], y[:-4, 5:-5], y[:-4, :-10]
    taps = [west4, west10, upper, upper5, upper10]
    floor = np.minimum.reduce(taps)
    span = np.maximum.reduce(taps) - floor
    support = np.minimum(center, np.maximum(y[4:, 9:-1], y[3:-1, 10:]))
    relief = np.maximum(0, support - floor)

    def reversal(a, b, c):
        return np.maximum(np.minimum(a-b, c-b), np.minimum(b-a, b-c))

    turn = np.maximum(reversal(center, west4, west10), reversal(upper, upper5, upper10))
    source = rgb[4:, 10:]
    rg = source[:, :, 0] - source[:, :, 1]
    gb = source[:, :, 1] - source[:, :, 2]
    eye_weight = np.clip(np.minimum.reduce([
        2*(relief-11), 2*(48-floor), 2*(center-38), 2*(96-center), 2*(22-rg), 3*(10-gb)
    ]), 0, 16)
    strand_weight = np.clip(np.minimum.reduce([
        3*(relief-3), 3*(turn-1), 60-span, 4*(rg-2), 4*gb,
        2*(80-floor), 2*(104-center), 2*(25-rg), 2*(38-np.ptp(source, axis=2))
    ]), 0, 16)
    eye_target = np.minimum(170, 2*support + np.minimum(32, relief))
    strand_target = np.minimum(185, 2*center + np.minimum(24, relief) + 10)
    base_y = luma(graded).reshape(height, width)[4:, 10:]
    lift = np.maximum(eye_weight*np.maximum(0, eye_target-base_y),
                      strand_weight*np.maximum(0, strand_target-base_y)) // 16
    family = families.reshape(height, width)[4:, 10:]
    use = (center >= 44) & (((family == 1) & (lift >= 8)) |
                            ((family == 0) & (lift >= 24) & (rg <= center//6 + 6)))
    if light_neutrals:
        # A low-chroma, supported light sample can belong to the neutral ramp
        # even when its camera luminance is well below the display midtones.
        eligible = ((center >= 44) & (center <= 102) & (support >= center-3)
                    & (rg >= -3) & (rg <= 11) & (gb >= -2) & (gb <= 11)
                    & (floor <= 58) & (family <= 1)
                    & (relief >= 8) & (base_y >= 65) & ((floor <= 45) | (turn >= 3)))
        desired = np.minimum(base_y+46, np.minimum(176, 2*support+31))
        promote = eligible & (desired > base_y+lift)
        lift = np.where(promote, desired-base_y, lift)
        use |= promote
    tint = np.trunc((source-center[:, :, None])/4).astype(np.int32)
    detail = np.clip((base_y + lift)[:, :, None] + tint, 0, 255)
    family[use] = 1
    graded.reshape(height, width, 3)[4:, 10:][use] = detail[use]
    return graded, families


def ridge_support(y, rg, gb):
    """Per-row seed count, six-row texture votes and best two-flank crest match."""
    flank = np.maximum(np.roll(y, 4, axis=1), np.roll(y, -4, axis=1))
    seed = ((y >= flank+5) & (rg >= 4) & (rg <= 24) & (gb >= 2) & (gb <= 14)
            & (y >= 45) & (y <= 112))
    start = seed & ~np.roll(seed, 1, axis=1)
    # Only complete windows are applied below. Discard all wrapped borders.
    hits = sum(np.roll(seed, dx, axis=1).astype(np.int32) for dx in range(-15, 17))
    runs = sum(np.roll(start, dx, axis=1).astype(np.int32) for dx in range(-15, 17))
    dense = (hits >= 3) & (runs >= 2)
    votes = sum(np.roll(dense, dy, axis=0).astype(np.int32) for dy in range(1, 7))
    track = np.maximum.reduce([
        np.minimum(y, np.roll(y, (1, dx), axis=(0, 1))) -
        np.roll(flank, (1, dx), axis=(0, 1)) for dx in (-2, 0, 2)
    ])
    return hits, votes, track


def strand_queries(raw, width, graded, families):
    """Compare the present sample with three nearby crests in the prior row."""
    rgb = np.frombuffer(raw, np.uint8).reshape(-1, width, 3).astype(np.int32)
    height = len(rgb)
    if width <= 40 or height <= 6:
        return graded, families
    y = luma(rgb.reshape(-1, 3)).reshape(height, width)
    rg = rgb[:, :, 0] - rgb[:, :, 1]
    gb = rgb[:, :, 1] - rgb[:, :, 2]
    hits, votes, track = ridge_support(y, rg, gb)
    weight = np.clip(np.minimum.reduce([(votes-1)*6, (np.roll(hits, 1, axis=0)+1)*3,
                                        2*(track+8), 4*(y//6+3-rg)]), 0, 16)
    family = families.reshape(height, width)
    base_y = luma(graded).reshape(height, width)
    target = np.minimum(184, 2*y + np.clip(track, -8, 20) + 20)
    lift = weight*np.maximum(0, target-base_y)//16
    use = ((lift >= 8) & (family <= 1) & (rg >= 2) & (rg <= 26) & (gb >= 1)
           & (gb <= 16) & (y >= 38) & (y <= 108))
    crest_gain = np.minimum(172, 2*y + np.minimum(16, track)) - base_y
    crest = ((votes >= 1) & (track >= 2) & (family <= 1) & (rg >= 1) & (rg <= 12)
             & (gb >= 0) & (gb <= 14) & (y >= 42) & (y <= 125) & (crest_gain >= 8))
    lift = np.where(crest, crest_gain, lift)
    use |= crest
    strand_y = np.minimum(180, y + y//2 + np.clip(track, 0, 16) + 32 + 8*(family == 0))
    silver = ((rg >= 1) & (rg <= 12) & (gb >= 0) & (gb <= 16) & (y >= 42) & (y <= 125))
    neutral = (family == 1) & (votes >= 1) & (track >= 2) & (strand_y >= base_y-24)
    warm = ((family == 0) & (rg <= gb) & (track >= -4) & ((votes >= 1) | (track >= 4))
            & (strand_y >= base_y+8))
    guided = silver & (neutral | warm)
    lift = np.where(guided, strand_y-base_y, lift)
    use |= guided
    use[:6] = False
    use[:, :21] = False
    use[:, -19:] = False
    tint = np.trunc((rgb-y[:, :, None])/4).astype(np.int32)
    graded.reshape(height, width, 3)[use] = np.clip((base_y+lift)[:, :, None]+tint, 0, 255)[use]
    family[use] = 1
    return graded, families


def tone_continuity(raw, width, graded, families):
    """Smooth matte luminance along a connected vertical surface before lookup."""
    camera = np.frombuffer(raw, np.uint8).reshape(-1, 3).astype(np.int16)
    camera_y = luma(camera).reshape(-1, width)
    matte_y = luma(graded).reshape(-1, width)
    family = families.reshape(-1, width)
    filtered = matte_y.copy()
    for row in range(1, len(filtered)):
        above = filtered[row-1]
        same_surface = ((family[row] == family[row-1])
                        & (np.abs(camera_y[row]-camera_y[row-1]) <= 12)
                        & (np.abs(matte_y[row]-above) <= 72))
        filtered[row] = np.where(same_surface, (3*above+matte_y[row]+2)//4, matte_y[row])
    offset = (filtered-matte_y).reshape(-1, 1)
    return np.clip(graded+offset, 0, 255)


def learn(raw, width):
    from .live_portrait_context import queries
    rgb,family = queries(raw,width)
    samples = rgb[::16]
    f = family[::16]
    y = luma(samples)
    bins = 18+2*(f-2)+(y >= 145)
    for group,first,end in [(0,0,6),(1,6,18)]:
        anchors = luma(SEEDS[first:end])
        bins[f==group] = first+np.searchsorted(anchors[1:]+anchors[:-1],2*y[f==group],side="right")
    palette = SEEDS.copy()
    for i in range(30):
        hits = samples[bins==i]
        if len(hits)>=4:
            palette[i] = hits.sum(axis=0)//len(hits)
    return palette


def check(previous, current, width, words, output):
    palette = learn(previous,width)
    observed = np.array([list(bytes.fromhex(w)) for w in words])
    if not np.array_equal(palette,observed):
        raise ValueError("Live LUT readback differs from the preceding frame's learned centroids")
    from .live_portrait_context import queries
    base = queries(current,width)
    graded,family = highlight_queries(current,width,*base)
    graded,family = strand_queries(current, width, graded, family)
    graded = tone_continuity(current, width, graded, family)
    expected = np.empty_like(graded,dtype=np.uint8)
    for f in range(8):
        first,end = [(0,6),(6,18)][f] if f < 2 else (18+2*(f-2),20+2*(f-2))
        candidates = palette[first:end]
        mask = family==f
        pixels = graded[mask]
        # Take the first minimum, including exact RGB-distance ties.
        distance = np.stack([np.sum((pixels-c)**2,axis=1) for c in candidates],axis=1)
        expected[mask] = candidates[distance.argmin(axis=1)]
    actual = np.frombuffer(output,dtype=np.uint8).reshape(-1,3)
    if not np.array_equal(expected,actual):
        raise ValueError("Live clustered RGB differs from the nearest eligible centroid")
    return [int(np.sum(np.all(actual[family==0]==color,axis=1))) for color in palette[:6]]
