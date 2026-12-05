"""Reference for repeated still frames using the rgb_image_balance RTL defaults."""
import numpy as np

# Also allow running generate_palettes.py directly from its tools directory.
if __package__:
    from . import rgb_reference_grade_model as reference_grade
    from . import rgb_black_level_pedestal_removal_model as pedestal
    from . import rgb_bad_pixel_correction_noise_reduction_model as spatial
    from . import rgb_colour_balance_model as white_balance
    from . import rgb_contrast_balance_histogram_model as contrast
    from . import rgb_gamma_tone_curve_model as gamma
    from . import rgb_local_contrast_model as local
    from . import rgb_saturation_balance_model as saturation
    from . import rgb_edge_preserving_smoothing_model as smoothing
else:
    import rgb_reference_grade_model as reference_grade
    import rgb_black_level_pedestal_removal_model as pedestal
    import rgb_bad_pixel_correction_noise_reduction_model as spatial
    import rgb_colour_balance_model as white_balance
    import rgb_contrast_balance_histogram_model as contrast
    import rgb_gamma_tone_curve_model as gamma
    import rgb_local_contrast_model as local
    import rgb_saturation_balance_model as saturation
    import rgb_edge_preserving_smoothing_model as smoothing


FRAMES = 6
ONE = 4096


def camera_gain_capture(stem):
    """Recorded gain configuration of the supplied testbench fixtures."""
    return stem.upper() in ("PIC4", "PIC5")


def exposure_gain(frame):
    pixels = frame.astype(np.int32)
    y = (77*pixels[:,:,0] + 150*pixels[:,:,1] + 29*pixels[:,:,2]) >> 8
    h, w = y.shape
    center = y[h//4:h-h//4, w//4:w-w//4]
    sum_y = int(y.sum(dtype=np.int64) + center.sum(dtype=np.int64))
    mean_gain = (110 * (y.size + center.size) * ONE) // max(sum_y, 1)
    bins = np.bincount(y.ravel(), minlength=256)
    rank = 1 + (y.size >> 7)
    highlight = 255 - np.searchsorted(np.cumsum(bins[::-1]), rank)
    ceiling = (235 * ONE) // max(1, int(highlight))
    return max(2048, min(16384, mean_gain, ceiling))


def corrected_frame(rgb, frames=FRAMES, *, reference_balance=True, stage6=False, calibration_inputs=False, preserve_camera_gain=False):
    """Predict the captured frame for the image testbench's repeated-frame timing.

    Histogram and gain solvers snapshot at SOF and apply frame N's
    measurement at N+2. Tile means are solved at EOF during the bench's
    vertical blank, so frame N+1 uses tiles measured in N.
    """
    if frames < 1:
        raise ValueError("frames must be positive")
    if preserve_camera_gain:
        clean = spatial.run(rgb, strength=8, joint_rgb=True)[0]
        if stage6:
            return clean
        mean = local.tile_means(clean) if frames > 1 else np.full((local.TY, local.TX), 128, np.int32)
        if calibration_inputs:
            return clean, None
        toned = local.apply(clean, mean, detail=0, equal=2, limit=6)
        return smoothing.run(toned, passes=2, green_surfaces=False)
    black = pedestal.levels(rgb, link=True)[0]
    filtered = {}
    history = []
    gr, gb, ae, sat_gain = ONE, ONE, ONE, ONE
    lo, hi = 0, 255
    active_mean = np.full((local.TY, local.TX), 128, np.int32)
    active_warmth = active_mean.copy()
    lut = gamma.curve("cartoon")
    for i in range(frames):
        if i >= 2:
            r, b, exposure, low, high, sat = history[i-2]
            if i == 2:
                gr, gb, ae, lo, hi, sat_gain = r, b, exposure, low, high, sat
            else:
                gr += (r-gr) >> 2
                gb += (b-gb) >> 2
                if abs(exposure-ae) >= ae >> 5:
                    ae += (exposure-ae) >> 2
                lo += (low-lo) >> 2
                hi += (high-hi) >> 2
                sat_gain += (sat-sat_gain) >> 2
        level = 0 if i < 2 else black
        if level not in filtered:
            linear = pedestal.apply(rgb, [level]*3)[0] if level else rgb
            denoised = spatial.run(linear, strength=8, joint_rgb=True)[0]
            r, _, b, _ = white_balance.gains(denoised)
            filtered[level] = denoised, r, b
        denoised, r, b = filtered[level]
        # The CCM in the default profile is identity until sensor calibration.
        balanced = white_balance.apply(denoised, gr, ONE, gb)
        exposed = white_balance.apply(balanced, ae, ae, ae)
        offset, stretch = contrast.params(lo, hi, strength=8)
        stretched = contrast.apply(exposed, offset, stretch)
        if i+1 == frames:
            if calibration_inputs or (reference_balance and level >= 12 and not stage6):
                region = None
                if i > 0:
                    region = (local.interpolate(active_mean, *rgb.shape[:2]),
                              local.interpolate(active_warmth, *rgb.shape[:2]))
                if calibration_inputs:
                    return stretched, region
                return smoothing.run(reference_grade.apply(stretched, region), green_surfaces=False)
            if stage6:
                return stretched
        toned = lut[stretched]
        enhanced = local.apply(toned, active_mean)
        if i+1 == frames:
            return smoothing.run(saturation.apply(enhanced, sat_gain, shadow_chroma=True), green_surfaces=True)
        low, high = contrast.measure(exposed)
        history.append((r, b, exposure_gain(balanced), low, high, saturation.estimate(enhanced)))
        target = local.tile_means(toned)
        active_mean = target if i == 0 else active_mean + ((target-active_mean) >> 1)
        if reference_balance or calibration_inputs:
            warm = local.warmth_means(toned)
            active_warmth = warm if i == 0 else active_warmth + ((warm-active_warmth) >> 1)
