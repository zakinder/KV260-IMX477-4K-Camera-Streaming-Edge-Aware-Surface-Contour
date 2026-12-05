"""Fixed-point model of the streaming spatial palette address."""
import numpy as np


def _smooth_axis(samples, axis):
    rows = np.swapaxes(samples, 0, axis)
    out = np.empty_like(rows)
    state = rows[0] * 16
    out[0] = rows[0]
    shifts = np.array([2, 2, 2, 3])
    for i in range(1, len(rows)):
        target = rows[i] * 16
        jump = np.max(np.abs(rows[i, :, :3] - ((state[:, :3]+8) >> 4)), axis=1) > 12
        state += (target-state) >> shifts
        state[jump, :3] = target[jump, :3]
        out[i] = (state+8) >> 4
    return np.swapaxes(out, 0, axis)


def surface_address(spatial):
    r, g, b = spatial.astype(np.int32).transpose(2, 0, 1)
    y = (r + 2*g + b) >> 2
    stack = np.stack((r, g, b, y), axis=-1)
    r, g, b, background = _smooth_axis(_smooth_axis(stack, 1), 0).transpose(2, 0, 1)
    return ((((r+2*g+b) >> 4) << 12)
            | (np.clip((r-g+12) >> 1, 0, 31) << 7)
            | (np.clip((g-b+12) >> 2, 0, 15) << 3)
            | np.clip(((background-y) >> 2) + 4, 0, 7))
