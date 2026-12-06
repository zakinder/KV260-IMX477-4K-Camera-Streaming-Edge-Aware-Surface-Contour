"""Stream-derived neutral detail shared by the feedback preview and scoreboard."""
import numpy as np

from .check_live_matte import luma, ridge_support


def regional_offset(medium_y, broad_y, broad_gb, dense):
    dim = np.select([broad_gb <= 5, medium_y > 70, broad_y <= 61, medium_y <= 39],
                    [-10, -8, np.where(medium_y <= 36, 29, 4), -14], default=-1)
    bright = np.where(dense, np.where(medium_y <= 45, -9, 23),
                      np.select([broad_gb <= 7, medium_y <= 46], [-15, -12], default=7))
    return np.where(broad_y <= 76, dim, np.where(broad_gb > 10, -2, bright)).astype(np.int16)


def confirmed_queries(raw, width, skip, graded, families, context):
    """Use at most six preceding raw rows. Grade/context cover the new rows."""
    raw_rgb = np.frombuffer(raw, np.uint8).reshape(-1, width, 3).astype(np.int16)
    all_y = luma(raw_rgb.reshape(-1, 3)).reshape(-1, width)
    all_rg = raw_rgb[:,:,0] - raw_rgb[:,:,1]
    all_gb = raw_rgb[:,:,1] - raw_rgb[:,:,2]
    _, all_votes, all_track = ridge_support(all_y, all_rg, all_gb)
    y, rg, gb, votes, track = (p[skip:] for p in (all_y, all_rg, all_gb, all_votes, all_track))
    fine, medium, broad, medium_rg, broad_rg, broad_gb = context.reshape(-1,width,6).transpose(2,0,1)
    grade_y = luma(graded).reshape(-1, width)
    family = families.reshape(-1, width).copy()

    def tap(rows, cols):
        return np.roll(all_y, (rows, cols), axis=(0, 1))[skip:]

    west, north, northwest = tap(0,1), tap(1,0), tap(1,1)
    close = sum((np.abs(t-y) <= 6).astype(np.uint8) for t in (west,north,northwest))
    floor = np.minimum.reduce([tap(0,4), tap(0,10), tap(4,0), tap(4,5), tap(4,10)])
    support = np.minimum(y, np.maximum(west, north))
    relief = support - floor
    connected = close >= 2
    connected[:max(0, 4-skip)] = False
    connected[:, :10] = False
    eye = (connected & (family <= 1) & (y >= 38) & (y <= 112) &
           (rg >= -5) & (rg <= 20) & (gb >= -4) & (gb <= 15) &
           (floor <= 52) & (relief >= 7) & (medium <= 40) &
           (((grade_y <= 87) & (relief > 13) & (((gb <= 3) & (medium_rg > 0)) | ((gb > 3) & (rg > 5)))) |
            ((grade_y > 87) & (gb <= 3) & ((grade_y > 100) | (relief > 12)))))

    dense = votes >= 1
    crest = track >= 2
    prediction = (3*y + 4*fine + 11*grade_y + medium + 120)//16
    prediction += regional_offset(medium, broad, broad_gb, dense)
    strong = dense & crest & (broad_rg >= 6) & (broad >= medium+8) & (medium_rg <= 14) & (rg <= 15)
    prediction += np.where(strong, np.clip(y-medium+track, 0, 24), 0)
    fiber = ((family <= 1) & (y >= 36) & (y <= 128) &
             (rg >= -3) & (rg <= 22) & (gb >= -3) & (gb <= 18) &
             (dense | crest | ((y >= medium+3) & connected & (relief >= 8) & (broad_rg >= 5))))
    silver = ((family == 1) |
              ((prediction >= grade_y+12) & (rg <= 13) & (gb <= 13) & (crest | (votes >= 2))) |
              ((prediction >= grade_y+8) & (rg <= 16) & (gb <= 16) & (broad_rg >= 5) &
               (crest | dense | (y >= medium+6))))
    fiber &= silver
    fiber[:max(0, 6-skip)] = False
    fiber[:, :21] = False
    fiber[:, -19:] = False
    target = np.clip(grade_y + np.clip(prediction-grade_y, -35, 74), 0, 224)
    target = np.where(eye, np.minimum(182, 2*support+34), target)
    accept = eye | fiber
    result = graded.reshape(-1, width, 3).astype(np.int16, copy=True)
    rgb = raw_rgb[skip:][accept]
    tint = np.trunc((rgb-y[accept,None])/4).astype(np.int16)
    result[accept] = np.clip(target[accept,None]+tint, 0, 255)
    family[accept] = 1
    return result, family
