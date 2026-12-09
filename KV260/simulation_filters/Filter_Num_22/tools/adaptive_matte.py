"""Build a six-tone skin map and a 30-entry palette from one balanced frame."""
import numpy as np

from .matte_model import _address, _cross_pass

# Only the original capture may use the manually calibrated PIC4 profile.
PIC4_SHA256 = "12cc844cdfd55ce796341129cef407eadb10c0d13fd31a54414beec11ce6fc54"


def scene_colors(pixels):
    """Fit 24 scene colours to a weighted RGB555 histogram."""
    if not len(pixels):
        return np.repeat(np.linspace(12, 244, 24).round()[:, None], 3, axis=1)
    r, g, b = (pixels.astype(np.int32) >> 3).T
    bins = (r << 10) | (g << 5) | b
    count = np.bincount(bins, minlength=32768)
    used = count > 0
    points = np.stack([np.bincount(bins, weights=c, minlength=32768)[used] / count[used]
                       for c in pixels.T], axis=1)
    weights = count[used] ** 0.8
    centers = [points[weights.argmax()]]
    distance = np.sum((points - centers[0]) ** 2, axis=1)
    for _ in range(1, min(24, len(points))):
        center = points[np.argmax(weights * distance)]
        centers.append(center)
        distance = np.minimum(distance, np.sum((points - center) ** 2, axis=1))
    centers = np.array(centers)
    for _ in range(16):
        nearest = np.argmin(np.sum((points[:, None] - centers) ** 2, axis=2), axis=1)
        mass = np.bincount(nearest, weights, minlength=len(centers))
        updated = centers.copy()
        for channel in range(3):
            totals = np.bincount(nearest, weights * points[:, channel], minlength=len(centers))
            np.divide(totals, mass, out=updated[:, channel], where=mass > 0)
        if np.array_equal(updated, centers):
            break
        centers = updated
    return np.pad(np.rint(centers), ((0, 24-len(centers)), (0, 0)), mode="edge")


def write_profile(corrected, directory):
    # Sample after the same two edge-limited passes that drive the RTL address.
    stride = max(1, int(np.ceil(np.sqrt(corrected.shape[0]*corrected.shape[1] / 131072))))
    spatial = _cross_pass(_cross_pass(corrected))[::stride, ::stride]
    addresses = _address(spatial).ravel()
    pixels = spatial.reshape(-1, 3).astype(np.int32)
    r, g, b = pixels.T
    y = (r + 2*g + b) // 4
    rg, gb = r-g, g-b
    warm = ((rg >= 6) & (gb >= 1) & (rg <= 94) & (gb <= 64)
            & (8*rg >= y) & (5*(rg+gb) >= y)
            & (rg <= 3*gb+22) & (gb <= rg+4) & (y >= 24) & (y <= 241))
    count = np.bincount(addresses, minlength=32768)
    votes = np.bincount(addresses[warm], minlength=32768)
    # Clipped chroma addresses can contain several hues. Require a majority
    # of actual warm samples before assigning that whole cell to a skin tone.
    accepted = (votes > 0) & (4*votes >= 3*count)
    if warm.sum() < max(24, len(y)//1000):
        accepted[:] = False
    skin = accepted[addresses]
    samples = skin & warm
    if samples.any():
        levels = np.quantile(y[samples], [0.04, 0.20, 0.39, 0.59, 0.79, 0.96])
        # The hardware has only 32 luma bins. Keep all six stops addressable.
        bins = np.clip((levels // 8).astype(int), np.arange(6), 26+np.arange(6))
        bins = np.maximum.accumulate(bins - np.arange(6)) + np.arange(6)
        # Estimate a separate chroma for each stop. Shadow skin generally has
        # less chroma than lit skin. Sparse stops borrow the frame median.
        delta = pixels[samples] - y[samples, None]
        offsets = np.tile(np.median(delta, axis=0), (6, 1))
        group = np.argmin(np.abs((y[samples] >> 3)[:, None]-bins), axis=1)
        for i in range(6):
            members = delta[group == i]
            if len(members) >= 12:
                offsets[i] = np.median(members, axis=0)
    else:
        bins = np.array([5, 9, 13, 17, 21, 25])
        offsets = np.array([23, -4, -15])
    skin_colors = np.clip(bins[:, None]*8+4 + offsets, 0, 255)
    # 0x8000 passes the smoothed RGB to the classifier without reducing hue
    # to the saturated chroma bins of the skin address.
    table = np.full(32768, 0x8000, dtype=np.uint16)
    luma_bins = np.flatnonzero(accepted) >> 10
    slots = np.argmin(np.abs(luma_bins[:, None] - bins), axis=1) + 1
    table[accepted] = 0x8000 | slots
    colors = np.rint(np.vstack((skin_colors, scene_colors(pixels[~skin])))).astype(np.uint8)
    directory.mkdir()
    np.savetxt(directory / "matte_class_map.hex", table, fmt="%04X")
    (directory / "matte_palette.hex").write_text(
        "".join(bytes(c).hex().upper() + "\n" for c in colors), encoding="ascii")
    return colors[:6]
