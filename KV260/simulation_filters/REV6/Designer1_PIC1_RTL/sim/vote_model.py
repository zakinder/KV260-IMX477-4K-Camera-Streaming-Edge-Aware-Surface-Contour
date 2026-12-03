"""Pre-quantization voting on signed local luminance and opponent-color residuals."""
import numpy as np
from stroke_model import luma, shift


REGION_THRESHOLD = 5
CONTEXT_LIMIT = 3
DIRECTION_KNEE = 12


def compatible_region(sector, broad, dark_q2, light_q2):
    """Measure the center-side surface before the broad tone band is chosen."""
    side_sum = np.zeros_like(sector)
    counts = []
    for radius, directions in ((3, ((0,-1),(-1,0),(1,0),(0,1))),
                               (7, ((-1,-1),(1,-1),(-1,1),(1,1)))):
        count = np.zeros(sector.shape[:2], dtype=np.int16)
        for dy, dx in directions:
            difference = shift(sector, dy*radius, dx*radius) - sector
            allowed = np.max(np.abs(difference), axis=-1) < REGION_THRESHOLD
            count += allowed
            side_sum += np.where(allowed[...,None], difference, 0)
        counts.append(count)
    near, far = counts
    supported = (near >= 2) & (near < 4) & (far >= 1) & (far < 4) & (near + far >= 4)
    r, g, b = np.moveaxis(sector - broad, -1, 0)
    evidence = np.maximum(dark_q2, light_q2).astype(np.int16)
    strength = np.maximum.reduce((np.abs(luma(sector)-luma(broad)),
                                  np.abs(r-g), np.abs(g-b), evidence//8))
    gain = np.clip(2*(DIRECTION_KNEE - evidence), 0, 16)
    gain = np.minimum(gain, np.clip(4*(18 - (broad[...,1]-broad[...,2])), 0, 16))
    return sector + (side_sum + 4)//8, (supported & (strength < 18)) * gain


def warm_flank_shift(sector, broad, dark_q2, light_q2):
    """Measure a two-scale step, then select the side supported by the center."""
    y4 = sector[...,0] + 2*sector[...,1] + sector[...,2]
    near, far = [], []
    for dy, dx in ((-1,0), (1,0), (0,-1), (0,1)):
        for radius, sides in ((3,near), (7,far)):
            # Smooth each flank along its tangent before comparing the two sides.
            flank = shift(y4, dy*radius, dx*radius) * 2
            for k in (-3, 3):
                flank += shift(y4, dy*radius+dx*k, dx*radius+dy*k)
            sides.append((flank+2)//4)
    levels = [(inner+outer+1)//2 for inner,outer in zip(near,far)]
    horizontal = np.abs(levels[2]-levels[3]) > np.abs(levels[0]-levels[1])
    def axis_pair(samples):
        return np.where(horizontal,samples[2],samples[0]), np.where(horizontal,samples[3],samples[1])
    first, second = axis_pair(levels)
    n0, n1 = axis_pair(near)
    f0, f1 = axis_pair(far)
    contrast = np.minimum(np.abs(n0-n1), np.abs(f0-f1))
    step = (np.sign(n0-n1) == np.sign(f0-f1)) & (contrast > 12)
    guide = (sum(near) + 4*y4 + 4)//8
    side = np.where(np.abs(guide-first) <= np.abs(guide-second), first, second)
    wide_y4 = broad[...,0] + 2*broad[...,1] + broad[...,2]
    weight = np.minimum(np.clip(4*(broad[...,0]-broad[...,1]-6),0,16),
                        np.clip(2*((wide_y4+2)//4-36),0,16))
    weight = np.minimum(weight, np.clip((36-np.maximum(dark_q2,light_q2).astype(np.int16))//2,0,16))
    correction = np.clip((side-wide_y4+2)//4,-4,4)
    scaled = (correction*weight+8)//16
    confidence = np.clip(2*(contrast-12), 0, 16)
    shift_codes = np.where(step,(scaled*confidence+8)//16,0)
    chroma_weight = np.clip(8*(broad[...,1]-broad[...,2]-12),0,16)
    return (shift_codes*chroma_weight+8)//16


def vote_surface(surface, surround, dark_q2, light_q2, return_owner=False):
    sector = surface.astype(np.int16)
    broad = surround.astype(np.int16)
    r, g, b = np.moveaxis(sector, -1, 0)
    wr, wg, wb = np.moveaxis(broad, -1, 0)
    level = luma(sector) - luma(broad)
    red_green = (r-g) - (wr-wg)
    green_blue = (g-b) - (wg-wb)
    magnitude = np.maximum.reduce((np.abs(level), np.abs(red_green), np.abs(green_blue)))
    # Equal magnitudes prefer Y, then R-G, then G-B. Zero produces a neutral tag.
    tag = np.where(magnitude == np.abs(level), np.sign(level),
                   np.where(magnitude == np.abs(red_green),
                            2*np.sign(red_green), 3*np.sign(green_blue)))
    accumulated = np.zeros_like(sector)
    if return_owner:
        own_sum = np.zeros_like(sector)
    votes = []
    for radius, directions in ((3, ((0,-1), (-1,0), (1,0), (0,1))),
                               (7, ((-1,-1), (1,-1), (-1,1), (1,1)))):
        count = np.zeros_like(level)
        for dy, dx in directions:
            neighbor = shift(sector, radius*dy, radius*dx)
            neighbor_tag = shift(tag, radius*dy, radius*dx)
            same_tag = (tag != 0) & (tag == neighbor_tag)
            offset = np.clip(neighbor-sector, -10, 10)
            count += same_tag
            accumulated += offset
            if return_owner:
                own_sum += same_tag[...,None] * offset
        votes.append(count)
    near_votes, far_votes = votes
    response = np.maximum(magnitude, np.maximum(dark_q2, light_q2)//8)
    supported = (near_votes>=2) & (far_votes>=2) & (near_votes+far_votes>=5)
    amount = np.where(response>=18, 0,
                      np.where((response>=3) & supported, 4,
                               np.where(response>=2, 12, 16)))
    # A dead band avoids flipping an established band for sub-three-code means.
    amount = np.where(np.abs(accumulated).max(axis=2)>=23, amount, 0)
    offset = (accumulated+4)//8
    voted = np.clip(sector + (amount[...,None]*offset+8)//16, 0, 255)
    same_side, weight = compatible_region(sector, broad, dark_q2, light_q2)
    voted += ((same_side-voted)*weight[...,None]+8)//16
    voted = np.clip(voted + warm_flank_shift(sector,broad,dark_q2,light_q2)[...,None],0,255)
    if return_owner:
        own_color = sector + (own_sum+4)//8
        score = np.maximum(2*magnitude, np.maximum(dark_q2,light_q2).astype(np.int16)//4)
        return voted, own_color, score
    return voted


def region_context(surface, surround, dark_q2, light_q2, merge_score=None,
                   region_track_threshold=6, contour_track_threshold=18):
    """Bound the broad-context pull using the signed difference of nested spatial means."""
    sector = surface.astype(np.int16)
    level = sector[...,0] + 2*sector[...,1] + sector[...,2]
    near_sum = np.zeros_like(level, dtype=np.int32)
    full_sum = np.zeros_like(near_sum)
    for dy in (-7, -3, 0, 3, 7):
        for dx in (-7, -3, 0, 3, 7):
            tap = shift(level, dy, dx)
            full_sum += tap
            if abs(dx) <= 3 and abs(dy) <= 3:
                near_sum += tap
    inner = (near_sum + 4)//9
    outer = (full_sum + 12)//25
    r, g, b = np.moveaxis(surround.astype(np.int16), -1, 0)
    broad = r + 2*g + b
    delta = inner - outer
    selected = (np.abs(delta) >= 2) & (np.abs(delta) <= 40)
    selected &= ((delta > 0) & (inner > broad)) | ((delta < 0) & (inner < broad))
    y = (broad+2)//4
    exposure = y + r - b
    weight = np.minimum(np.clip(2*(98-exposure),0,16), np.clip(2*(y-32),0,16))
    directional = np.maximum(dark_q2, light_q2).astype(np.int16)
    weight = np.minimum(weight, np.clip((36-directional)//2,0,16))
    change = (np.clip((delta+1)//2,-3,3)*weight + 8)//16
    context = np.clip(surround.astype(np.int16) + np.where(selected,change,0)[...,None], 0, 255)
    flank = warm_flank_shift(sector,surround.astype(np.int16),dark_q2,light_q2)
    context = np.clip(context + ((flank+2)//4)[...,None],0,255).astype(np.int16)
    same_side, weight = compatible_region(sector, surround.astype(np.int16), dark_q2, light_q2)
    correction = np.clip((same_side-context+1)//2, -CONTEXT_LIMIT, CONTEXT_LIMIT)
    context = np.clip(context + (correction*weight[...,None]+8)//16, 0, 255)
    # A signed one-code change is possible only when both neighborhood
    # means agree on the warm region's side of the broad reference level.
    warm_change = np.where((inner-broad >= 4) & (outer > broad), 1,
                           np.where((inner-broad <= -8) & (outer < broad), -1, 0))
    warm_weight = np.minimum(np.clip(2*(y-45),0,16), np.clip(4*(g-b-12),0,16))
    context = np.clip(context + ((warm_change*warm_weight+8)//16)[...,None], 0, 255).astype(np.int16)
    if merge_score is None:
        return context
    # The weaker signed displacement sets the available evidence. Raw
    # direction information stays on its original independent contour path.
    near_delta, far_delta = inner-broad, outer-broad
    same_polarity = np.sign(near_delta) == np.sign(far_delta)
    support = np.clip(2*(np.minimum(abs(near_delta),abs(far_delta))-1), 0, 16)
    response = np.clip(4*(merge_score-region_track_threshold+1), 0, 16)
    guard = np.minimum(support,response) * same_polarity * (merge_score<2*contour_track_threshold)
    return context, guard
