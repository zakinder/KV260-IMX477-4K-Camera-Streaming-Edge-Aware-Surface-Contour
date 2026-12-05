"""Reference for repeated still frames using the on-board precluster settings."""
import numpy as np

# Also allow running generate_palettes.py directly from its tools directory.
if __package__:
    from . import rgb_black_level_pedestal_removal_model as pedestal
    from . import rgb_bad_pixel_correction_noise_reduction_model as spatial
    from . import rgb_colour_balance_model as white_balance
else:
    import rgb_black_level_pedestal_removal_model as pedestal
    import rgb_bad_pixel_correction_noise_reduction_model as spatial
    import rgb_colour_balance_model as white_balance


FRAMES = 6
ONE = 4096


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


def corrected_frame(rgb, frames=FRAMES):
    """Predict the final accepted frame, including SOF latching and IIR history."""
    black = pedestal.levels(rgb, link=True)
    filtered = {}
    estimates = []
    gr, gb, ae = ONE, ONE, ONE
    for i in range(frames):
        # Stage statistics finish during the following frame. At the next SOF
        # the first estimate takes effect directly, then each IIR uses 1/4.
        if i >= 2:
            r, b, exposure = estimates[i-2]
            if i == 2:
                gr, gb, ae = r, b, exposure
            else:
                gr += (r - gr) >> 2
                gb += (b - gb) >> 2
                if abs(exposure - ae) >= ae >> 5:
                    ae += (exposure - ae) >> 2
        level = 0 if i < 2 else black[0]
        if level not in filtered:
            linear = pedestal.apply(rgb, [level]*3)[0] if level else rgb
            denoised = spatial.run(linear, strength=8)[0]
            r, _, b, _ = white_balance.gains(denoised)
            filtered[level] = denoised, r, b
        denoised, r, b = filtered[level]
        # The CCM in the default profile is identity until sensor calibration.
        balanced = white_balance.apply(denoised, gr, ONE, gb)
        if i+1 == frames:
            return white_balance.apply(balanced, ae, ae, ae)
        estimates.append((r, b, exposure_gain(balanced)))
    raise ValueError("frames must be positive")
