"""Measurements of medium-scale color transitions for same-coordinate RGB8 frames."""

import numpy as np
from scipy.ndimage import gaussian_filter, maximum_filter


def surface_features(rgb):
    """Measure smooth flank-to-flank contrast and signed opponent-color detail."""
    # Process channels separately to limit the peak memory cost of a full frame.
    channels = []
    opponent_flanks = {}
    previous_fine = None
    contrast = np.zeros(rgb.shape[:2], dtype=np.float32)
    for i in range(3):
        fine = gaussian_filter(rgb[..., i].astype(np.float32), 2.5, mode='nearest')
        outer = gaussian_filter(rgb[..., i].astype(np.float32), 9.0, mode='nearest')
        channels.append(fine - outer)
        if previous_fine is not None:
            opponent = previous_fine - fine
            pair = 'rg' if i == 1 else 'gb'
            for axis, direction in ((1, 'x'), (0, 'y')):
                k = np.arange(rgb.shape[axis])
                opponent_flanks[pair+'_'+direction] = (
                    np.take(opponent, np.minimum(k+6,rgb.shape[axis]-1),axis=axis)
                    - np.take(opponent, np.maximum(k-6,0),axis=axis))
        previous_fine = fine
        for axis in (0, 1):
            n = rgb.shape[axis]
            idx = np.arange(n)
            left = np.take(fine, np.maximum(0, idx-6), axis=axis)
            right = np.take(fine, np.minimum(n-1, idx+6), axis=axis)
            np.maximum(contrast, np.abs(left-right), out=contrast)
    r, g, b = channels
    band_y = 0.2126*r + 0.7152*g + 0.0722*b
    y = (0.2126*rgb[...,0] + 0.7152*rgb[...,1] + 0.0722*rgb[...,2]).astype(np.float32)
    fine_y = y - gaussian_filter(y, 1.2, mode='nearest')
    active = np.where(band_y >= 2, 1, np.where(band_y <= -2, -1, 0)).astype(np.int8)
    # Test eight same-polarity neighbors four pixels from the active center.
    h, w = active.shape
    pad = np.pad(active, 4, mode='edge')
    votes = np.zeros_like(active)
    for dy in (0, 4, 8):
        for dx in (0, 4, 8):
            if dy != 4 or dx != 4:
                votes += (pad[dy:dy+h, dx:dx+w] == active)
    coherent = np.where(votes >= 4, active, 0).astype(np.int8)
    # Signed luma contrasts let the reference choose the test locations and
    # direction. A low center between distinct surfaces flags a dark outline.
    mid_y = gaussian_filter(y, 2.5, mode='nearest')
    center_y = gaussian_filter(y, 0.8, mode='nearest')
    flanks = {}
    for axis, name in ((1, 'x'), (0, 'y')):
        index = np.arange(y.shape[axis])
        low = np.take(mid_y, np.maximum(index-6, 0), axis=axis)
        high = np.take(mid_y, np.minimum(index+6, y.shape[axis]-1), axis=axis)
        flanks['flank_'+name] = high-low
        flanks['dip_'+name] = np.minimum(high, low)-center_y
    return {
        **flanks,
        **opponent_flanks,
        'transition': (contrast >= 6.0) & (contrast <= 24.0),
        'band_y': band_y,
        'fine_y': fine_y,
        'coherent': coherent,
        'band_rg': r-g,
        'band_gb': g-b,
    }


def surface_mask(reference_edges):
    """Use one reference-defined evaluation area for every candidate."""
    return maximum_filter(reference_edges, size=17, mode='nearest') == 0


def surface_scores(candidate, reference, selected):
    """Score transition coverage/location and signed band error in a fixed mask."""
    a = candidate['transition'][selected]
    b = reference['transition'][selected]
    n = int(a.size)
    counts = int(a.sum()), int(b.sum())
    hit = int(np.count_nonzero(a & b))
    def average(key):
        delta = candidate[key][selected] - reference[key][selected]
        return float(np.abs(delta).mean()) if n else None
    chroma = None if not n else (average('band_rg') + average('band_gb')) / 2
    signs_a = candidate['coherent'][selected]
    signs_b = reference['coherent'][selected]
    support_n = int(np.count_nonzero(signs_a)) + int(np.count_nonzero(signs_b))
    sign_hits = int(np.count_nonzero((signs_a != 0) & (signs_a == signs_b)))
    def rms(source, key):
        return round(float(np.sqrt(np.mean(np.square(source[key][selected])))), 5) if n else None
    choose_x = np.abs(reference['flank_x']) >= np.abs(reference['flank_y'])
    ref_step = np.where(choose_x, reference['flank_x'], reference['flank_y'])
    ref_dip = np.where(choose_x, reference['dip_x'], reference['dip_y'])
    eligible = selected & (np.abs(ref_step) >= 6) & (np.abs(ref_step) <= 18) & (ref_dip <= 1)
    target = ref_step[eligible]
    step = np.where(choose_x, candidate['flank_x'], candidate['flank_y'])[eligible]
    dip = np.where(choose_x, candidate['dip_x'], candidate['dip_y'])[eligible]
    # Select the strongest artwork opponent-color step in either spatial direction.
    # At these reference positions, brightness alone barely distinguishes the two flanks.
    names = ('rg_x','rg_y','gb_x','gb_y')
    contrast = np.zeros_like(reference['flank_x'])
    match = np.zeros_like(contrast)
    ref_level = contrast.copy()
    ref_low = contrast.copy()
    output_low = contrast.copy()
    for key in names:
        greater = np.abs(reference[key]) > np.abs(contrast)
        contrast = np.where(greater, reference[key], contrast)
        match = np.where(greater, candidate[key], match)
        suffix = key[-1]
        ref_level = np.where(greater, reference['flank_'+suffix], ref_level)
        ref_low = np.where(greater, reference['dip_'+suffix], ref_low)
        output_low = np.where(greater, candidate['dip_'+suffix], output_low)
    chroma_only = selected & (np.abs(contrast)>=6) & (np.abs(contrast)<=18) & (np.abs(ref_level)<=3) & (ref_low<=1)
    color_step = np.sign(contrast[chroma_only])*match[chroma_only]
    kept = (color_step>=3) & (output_low[chroma_only]<=3)
    return {
        'artwork_medium_transition_pixels': int(target.size),
        'artwork_chroma_transition_pixels': int(color_step.size),
        'retained_chroma_without_dark_dip_pct': round(100*float(kept.mean()),5) if kept.size else None,
        'opponent_flank_mae': round(float(np.abs(contrast[chroma_only]-match[chroma_only]).mean()),5) if kept.size else None,
        'reference_mean_flank_contrast': round(float(np.abs(target).mean()), 5) if target.size else None,
        'candidate_signed_flank_contrast': round(float((np.sign(target)*step).mean()), 5) if target.size else None,
        'medium_flank_contrast_mae': round(float(np.abs(target-step).mean()), 5) if target.size else None,
        'weak_or_reversed_flank_pct': round(100*float((np.sign(target)*step < 3).mean()), 5) if target.size else None,
        'retained_without_dark_dip_pct': round(100*float(((np.sign(target)*step >= 3) & (dip <= 3)).mean()), 5) if target.size else None,
        'medium_flank_dark_dip_pct': round(100*float((dip > 3).mean()), 5) if target.size else None,
        'surface_pixel_count': n,
        'candidate_surface_fine_rms': rms(candidate, 'fine_y'),
        'reference_surface_fine_rms': rms(reference, 'fine_y'),
        'candidate_surface_medium_rms': rms(candidate, 'band_y'),
        'reference_surface_medium_rms': rms(reference, 'band_y'),
        'candidate_coherent_pct': round(100*np.count_nonzero(signs_a)/n, 5) if n else None,
        'reference_coherent_pct': round(100*np.count_nonzero(signs_b)/n, 5) if n else None,
        'coherent_polarity_f1': round(2*sign_hits/support_n, 6) if support_n else None,
        'candidate_transition_pct': round(100*counts[0]/n, 5) if n else None,
        'reference_transition_pct': round(100*counts[1]/n, 5) if n else None,
        'surface_transition_f1': round(2*hit/sum(counts), 6) if sum(counts) else None,
        'surface_luma_band_mae': round(average('band_y'), 5) if n else None,
        'surface_chroma_band_mae': round(chroma, 5) if n else None,
    }


def flat_components(flat):
    """Area of the largest flat interior and count of medium interiors in this ROI."""
    from scipy.ndimage import label
    components, n = label(flat, structure=np.ones((3, 3), dtype=bool))
    sizes = np.bincount(components.ravel(), minlength=n+1)[1:]
    mid = (sizes >= 32) & (sizes <= 1024)
    return {
        'largest_flat_component_pct': round(100*float(sizes.max())/flat.size, 5) if n else 0.,
        'medium_flat_component_count': int(mid.sum()),
    }

def medium_patch_match(candidate_sign, reference_sign, mask):
    """Same-sign medium patch overlap and tiny patch area on a common surface mask."""
    from scipy.ndimage import label

    iou_sum = 0.0
    coverage_sum = 0.0
    purity_sum = 0.0
    count = 0
    tiny_area = {'candidate': 0, 'reference': 0}
    tiny_count = {'candidate': 0, 'reference': 0}
    for sign in (-1, 1):
        cand, nc = label((candidate_sign == sign) & mask, structure=np.ones((3, 3)))
        ref, nr = label((reference_sign == sign) & mask, structure=np.ones((3, 3)))
        area_c = np.bincount(cand.ravel(), minlength=nc+1)
        area_r = np.bincount(ref.ravel(), minlength=nr+1)
        for source, areas in (('candidate', area_c[1:]), ('reference', area_r[1:])):
            small = areas[areas <= 15]
            tiny_count[source] += int(small.size)
            tiny_area[source] += int(small.sum())
        medium = (area_r >= 32) & (area_r <= 1024)
        medium[0] = False
        both = medium[ref] & (cand != 0)
        # Encode only overlapping positive component labels. A candidate of any
        # size can match, so a broad merged region is charged its entire area.
        pairs, common = np.unique(ref[both].astype(np.int64)*(nc+1)+cand[both], return_counts=True)
        rr, cc = np.divmod(pairs, nc+1)
        best = np.zeros(nr+1)
        np.maximum.at(best, rr, common / (area_r[rr]+area_c[cc]-common))
        # Use the greatest shared area to identify a reference patch's representative.
        # Break ties by smaller candidate area, then by component ID.
        if rr.size:
            order = np.lexsort((cc, area_c[cc], -common, rr))
            first = order[np.r_[True, np.diff(rr[order]) != 0]]
            coverage_sum += float(np.sum(common[first] / area_r[rr[first]]))
            purity_sum += float(np.sum(common[first] / area_c[cc[first]]))
        iou_sum += best[medium].sum()
        count += int(medium.sum())
    metrics = {'reference_medium_signed_patches': count,
               'mean_best_region_coverage': round(coverage_sum/count, 6) if count else None,
               'mean_best_region_purity': round(purity_sum/count, 6) if count else None,
               'mean_best_medium_patch_iou': round(float(iou_sum / count), 6) if count else None}
    selected = int(mask.sum())
    for source in tiny_count:
        metrics[source+'_tiny_signed_count'] = tiny_count[source]
        metrics[source+'_tiny_signed_surface_pct'] = round(100*tiny_area[source]/selected, 6) if selected else None
    return metrics

# These regions have fixed photograph coordinates. They are used only for evaluation.
HAIR_BOX = (700, 150, 910, 310)
CROWN_BOX = (1170, 16, 1550, 128)
EYE_BOX = (1170, 375, 1300, 529)
RIGHT_EYE_BOX = (1550, 420, 1575, 470)


def eye_bridge_levels(rgb):
    """First luma level that connects the brow and lid in each overlapping strip."""
    from scipy.ndimage import label

    def levels(box, brow_end, lid_start):
        x0, y0, x1, y1 = box
        pad = 10
        patch = rgb[y0-pad:y1+pad, x0-pad:x1+pad].astype(np.float32)
        y = .2126*patch[...,0] + .7152*patch[...,1] + .0722*patch[...,2]
        smooth = gaussian_filter(y, 2, mode='nearest')
        rows = smooth[pad+brow_end-y0:pad+lid_start-y0+1, pad:-pad]
        # Include the innermost row of each sampled dark band. A dark path may
        # vary in x, but must remain in this local window from brow to eyelid.
        result = []
        for start in range(rows.shape[1]-8):
            strip = rows[:,start:start+9]
            low, high = 0, 255
            while low < high:
                threshold = (low+high)//2
                ids, _ = label(strip <= threshold, structure=np.ones((3,3), dtype=bool))
                connected = np.intersect1d(ids[0][ids[0] != 0], ids[-1]).size > 0
                if connected:
                    high = threshold
                else:
                    low = threshold+1
            result.append(low)
        return np.array(result)

    return {'eye': levels(EYE_BOX, 429, 460), 'right_eye': levels(RIGHT_EYE_BOX, 437, 459)}


def eye_bridge_scores(candidate, reference):
    scores = {}
    for name, values in candidate.items():
        difference = values-reference[name]
        scores[name+'_bridge_median_luma'] = float(np.median(values))
        scores[name+'_bridge_luma_mae'] = round(float(np.abs(difference).mean()), 5)
        scores[name+'_bridge_first_luma_by_window'] = values.tolist()
    return scores


def anatomical_features(rgb):
    """Two hair-interior highlight masks and a vertical profile of the brow and eye."""
    from scipy.ndimage import label

    def smooth_roi(box, sigma):
        x0, y0, x1, y1 = box
        pad = 16  # exceeds SciPy's kernel radius for the selected sigma values
        patch = rgb[y0-pad:y1+pad, x0-pad:x1+pad].astype(np.float32)
        return gaussian_filter(patch, (sigma, sigma, 0), mode='nearest')[pad:-pad,pad:-pad]

    def highlight_regions(box):
        r, g, b = np.moveaxis(smooth_roi(box, 2.5), -1, 0)
        y = .2126*r+.7152*g+.0722*b
        highlight = (y >= 30) & (g-r >= 16) & (b-r >= 22)
        components, n = label(highlight, structure=np.ones((3, 3), dtype=bool))
        sizes = np.bincount(components.ravel(), minlength=n+1)[1:]
        keep = np.r_[False, sizes >= 64]
        return (keep[components], int(np.count_nonzero(keep)),
                round(100*float(sizes.max())/y.size, 5) if np.any(keep) else 0.)

    side, side_count, side_largest = highlight_regions(HAIR_BOX)
    crown, crown_count, crown_largest = highlight_regions(CROWN_BOX)
    eye = smooth_roi(EYE_BOX, 2)
    eye_y = .2126*eye[...,0] + .7152*eye[...,1] + .0722*eye[...,2]
    eye_profile = eye_y.mean(axis=1)
    def column_band(top, bottom):
        return eye_y[top-EYE_BOX[1]:bottom-EYE_BOX[1]].mean(axis=0)
    skin_gap = column_band(443, 452) - np.maximum(column_band(420, 430), column_band(460, 468))
    right_eye = smooth_roi(RIGHT_EYE_BOX, 2)
    right_y = .2126*right_eye[...,0] + .7152*right_eye[...,1] + .0722*right_eye[...,2]
    def right_band(top, bottom):
        return right_y[top-RIGHT_EYE_BOX[1]:bottom-RIGHT_EYE_BOX[1]].mean(axis=0)
    right_gap = right_band(448, 452) - np.maximum(right_band(434, 438), right_band(459, 463))
    lip_opponents = []
    for top, bottom in ((836, 847), (865, 877)):
        r, g, b = rgb[top:bottom,1370:1400].mean(axis=(0, 1))
        lip_opponents.append((r-g, g-b))
    return {'highlight': side, 'highlight_count': side_count, 'largest_highlight_pct': side_largest,
            'crown': crown, 'crown_count': crown_count, 'largest_crown_pct': crown_largest,
            'eye_profile': eye_profile, 'skin_gap': skin_gap, 'right_gap': right_gap,
            'lip_opponents': np.asarray(lip_opponents)}


def anatomical_scores(candidate, reference):
    hair = candidate['highlight']
    ref_hair = reference['highlight']
    def overlap_f1(a, b):
        n = int(a.sum()) + int(b.sum())
        return round(2*int((a & b).sum())/n, 6) if n else None

    crown = candidate['crown']
    eye = candidate['eye_profile']
    ref_eye = reference['eye_profile']
    # All rows below are absolute image coordinates inside EYE_BOX.
    def strip(y0, y1):
        return float(eye[y0-EYE_BOX[1]:y1-EYE_BOX[1]].mean())
    skin = strip(443, 452)
    lip = candidate['lip_opponents']
    return {
        'upper_lip_mean_rg': round(float(lip[0,0]), 5),
        'upper_lip_mean_gb': round(float(lip[0,1]), 5),
        'lower_lip_mean_rg': round(float(lip[1,0]), 5),
        'lower_lip_mean_gb': round(float(lip[1,1]), 5),
        'lip_opponent_mae': round(float(np.abs(lip-reference['lip_opponents']).mean()), 5),
        'eye_median_column_gap': round(float(np.median(candidate['skin_gap'])), 5),
        'eye_column_gap_mae': round(float(np.mean(np.abs(candidate['skin_gap']-reference['skin_gap']))), 5),
        'right_eye_median_column_gap': round(float(np.median(candidate['right_gap'])), 5),
        'right_eye_column_gap_mae': round(float(np.mean(np.abs(candidate['right_gap']-reference['right_gap']))), 5),
        'eye_brow_mean_luma': round(strip(420, 430), 5),
        'eye_skin_mean_luma': round(skin, 5),
        'eye_upper_lid_mean_luma': round(strip(460, 468), 5),
        'eye_skin_minus_brow_luma': round(skin - strip(420, 430), 5),
        'eye_skin_minus_lid_luma': round(skin - strip(460, 468), 5),
        'hair_highlight_coverage_pct': round(100*float(hair.mean()), 5),
        'largest_hair_highlight_pct': candidate['largest_highlight_pct'],
        'hair_highlight_count': candidate['highlight_count'],
        'hair_highlight_shape_f1': overlap_f1(hair, ref_hair),
        'crown_highlight_coverage_pct': round(100*float(crown.mean()), 5),
        'largest_crown_highlight_pct': candidate['largest_crown_pct'],
        'crown_highlight_count': candidate['crown_count'],
        'crown_highlight_shape_f1': overlap_f1(crown, reference['crown']),
        'eye_vertical_profile_mae': round(float(np.abs(eye-ref_eye).mean()), 5),
        'eye_four_row_contrast_mae': round(float(np.abs((eye[4:]-eye[:-4])-(ref_eye[4:]-ref_eye[:-4])).mean()), 5),
    }
