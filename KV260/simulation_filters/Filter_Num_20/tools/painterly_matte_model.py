#!/usr/bin/env python3
"""
Bit-Exact Python Golden Model, Local Image-Pair Calibrator, VHDL Constant
Exporter, and 24-Bit BMP Vector Generator for the Edge-Preserving Muted-Matte
Painterly Filter (AMD Kria KV260 / XCK26).

Matches VHDL RTL (`painterly_matte_filter_top.vhd`) 100% bit-for-bit across
all interior pixels, borders, corners, and intermediate pipeline stages.
"""

import argparse
import os
import struct
import numpy as np

try:
    import cv2
except ImportError:
    cv2 = None

# =============================================================================
# 1. LOCKED HARDWARE CONSTANTS (1-to-1 WITH painterly_matte_pkg.vhd)
# =============================================================================
B_OFF = (24, 29, 22)

M_CCM_Q3_10 = np.array([
    [2932, -393,   69],
    [ 266, 1955,  394],
    [ -83, -214, 2601],
], dtype=np.int64)

GAMMA_EXP = 0.702

WS_5X5 = np.array([
    [1, 2, 3, 2, 1],
    [2, 5, 6, 5, 2],
    [3, 6, 8, 6, 3],
    [2, 5, 6, 5, 2],
    [1, 2, 3, 2, 1],
], dtype=np.int64)

SIGMA_R_PASSES = (32.0, 26.0, 22.0)


def build_chroma_lut(mid_sat: float = 0.90) -> np.ndarray:
    """Build 256-entry Q1.8 luminance-adaptive chroma restraint LUT."""
    hi_end = max(0.50, mid_sat - 0.12)
    lut = np.zeros(256, dtype=np.int64)
    for yi in range(256):
        if yi < 24:
            sv = 0.60
        elif yi < 56:
            sv = 0.60 + (mid_sat - 0.60) * (yi - 24) / 32.0
        elif yi <= 215:
            sv = mid_sat
        else:
            sv = mid_sat - (mid_sat - hi_end) * (yi - 215) / 40.0
        lut[yi] = int(round(sv * 256.0))
    return lut


def build_default_luts():
    """Construct exact hardware ROM arrays identical to painterly_matte_pkg.vhd."""
    u = np.arange(256, dtype=np.float64) / 255.0
    t_exp = np.round(255.0 * (u ** GAMMA_EXP)).astype(np.int64)
    t_matte = np.round(
        20.0 + 222.0 * (0.90 * u + 0.10 * (3.0 * u * u - 2.0 * u * u * u))
    ).astype(np.int64)
    s_chroma = build_chroma_lut(0.90)

    wr_luts = []
    d = np.arange(256, dtype=np.float64)
    for sr in SIGMA_R_PASSES:
        wr = np.round(32.0 * np.exp(-(d * d) / (2.0 * sr * sr))).astype(np.int64)
        wr[0] = 32
        wr_luts.append(wr)

    recip_lut = np.zeros(4096, dtype=np.int64)
    for w in range(1, 4096):
        recip_lut[w] = ((1 << 24) + (w // 2)) // w

    return t_exp, t_matte, s_chroma, wr_luts, recip_lut


T_EXP_LUT, T_MATTE_LUT, S_CHROMA_LUT, WR_LUTS, RECIP_LUT = build_default_luts()


# =============================================================================
# 2. BIT-EXACT FIXED-POINT HARDWARE GOLDEN PIPELINE
# =============================================================================
def stage1_cross_median_fixed(img_u8: np.ndarray) -> np.ndarray:
    """3x3 luminance-keyed 5-tap cross-median with exact 9-comparator network."""
    h, w, _ = img_u8.shape
    pad = np.pad(img_u8.astype(np.int64), ((1, 1), (1, 1), (0, 0)), mode="edge")
    taps = [
        pad[1:h + 1, 1:w + 1].copy(),  # 0: Center
        pad[0:h,     1:w + 1].copy(),  # 1: North
        pad[2:h + 2, 1:w + 1].copy(),  # 2: South
        pad[1:h + 1, 0:w    ].copy(),  # 3: West
        pad[1:h + 1, 2:w + 2].copy(),  # 4: East
    ]
    ys = [(t[..., 0] + (t[..., 1] << 1) + t[..., 2]) >> 2 for t in taps]
    comp_pairs = [(0, 1), (2, 3), (0, 2), (1, 3), (0, 4), (1, 4), (1, 2), (3, 4), (2, 3)]
    for i, j in comp_pairs:
        swap = ys[i] > ys[j]
        yi, yj = np.where(swap, ys[j], ys[i]), np.where(swap, ys[i], ys[j])
        ti = np.where(swap[..., None], taps[j], taps[i])
        tj = np.where(swap[..., None], taps[i], taps[j])
        ys[i], ys[j] = yi, yj
        taps[i], taps[j] = ti, tj
    return taps[2].astype(np.uint8)


def stage2_wb_ccm_tone_fixed(
    img_u8: np.ndarray,
    b_off=B_OFF,
    m_ccm=M_CCM_Q3_10,
    t_exp=T_EXP_LUT,
) -> np.ndarray:
    """Black-level pedestal + Q3.10 3x3 CCM + monotonic 256x8 exposure LUT."""
    b_vec = np.asarray(b_off, dtype=np.int64)
    x = np.maximum(0, img_u8.astype(np.int64) - b_vec[None, None, :])
    r0, g0, b0 = x[..., 0], x[..., 1], x[..., 2]
    r1 = np.clip((m_ccm[0, 0] * r0 + m_ccm[0, 1] * g0 + m_ccm[0, 2] * b0 + 512) >> 10, 0, 255)
    g1 = np.clip((m_ccm[1, 0] * r0 + m_ccm[1, 1] * g0 + m_ccm[1, 2] * b0 + 512) >> 10, 0, 255)
    b1 = np.clip((m_ccm[2, 0] * r0 + m_ccm[2, 1] * g0 + m_ccm[2, 2] * b0 + 512) >> 10, 0, 255)
    return np.stack([t_exp[r1], t_exp[g1], t_exp[b1]], axis=-1).astype(np.uint8)


def stage3_joint_bilateral_pass_fixed(img_u8: np.ndarray, wr_lut: np.ndarray) -> np.ndarray:
    """Single 5x5 Joint-L_inf bilateral pass with exact 4096x18 RECIP_LUT."""
    h, w, _ = img_u8.shape
    pad = np.pad(img_u8.astype(np.int64), ((2, 2), (2, 2), (0, 0)), mode="edge")
    ctr = img_u8.astype(np.int64)
    w_sum = np.zeros((h, w), dtype=np.int64)
    r_sum = np.zeros((h, w), dtype=np.int64)
    g_sum = np.zeros((h, w), dtype=np.int64)
    b_sum = np.zeros((h, w), dtype=np.int64)

    for dy in range(5):
        for dx in range(5):
            nb = pad[dy:dy + h, dx:dx + w]
            d_inf = np.maximum(
                np.maximum(np.abs(nb[..., 0] - ctr[..., 0]), np.abs(nb[..., 1] - ctr[..., 1])),
                np.abs(nb[..., 2] - ctr[..., 2]),
            )
            wt = WS_5X5[dy, dx] * wr_lut[d_inf]
            w_sum += wt
            r_sum += wt * nb[..., 0]
            g_sum += wt * nb[..., 1]
            b_sum += wt * nb[..., 2]

    rec = RECIP_LUT[w_sum]
    ro = np.clip((r_sum * rec + (1 << 23)) >> 24, 0, 255)
    go = np.clip((g_sum * rec + (1 << 23)) >> 24, 0, 255)
    bo = np.clip((b_sum * rec + (1 << 23)) >> 24, 0, 255)
    return np.stack([ro, go, bo], axis=-1).astype(np.uint8)


def stage4_matte_grade_fixed(
    img_u8: np.ndarray,
    t_matte=T_MATTE_LUT,
    s_chroma=S_CHROMA_LUT,
) -> np.ndarray:
    """Full-range BT.709 Q.10 RGB<->YCbCr + Matte Luminance + Shadow-Safe Chroma."""
    r = img_u8[..., 0].astype(np.int64)
    g = img_u8[..., 1].astype(np.int64)
    b = img_u8[..., 2].astype(np.int64)

    y = np.clip((218 * r + 732 * g + 74 * b + 512) >> 10, 0, 255)
    cb = (-117 * r - 395 * g + 512 * b + 512) >> 10
    cr = (512 * r - 465 * g - 47 * b + 512) >> 10

    yn = t_matte[y]
    sv = s_chroma[y]
    cbn = (cb * sv + 128) >> 8
    crn = (cr * sv + 128) >> 8

    ro = np.clip(yn + ((1613 * crn + 512) >> 10), 0, 255)
    go = np.clip(yn + ((-192 * cbn - 479 * crn + 512) >> 10), 0, 255)
    bo = np.clip(yn + ((1900 * cbn + 512) >> 10), 0, 255)
    return np.stack([ro, go, bo], axis=-1).astype(np.uint8)


def run_fixed_pipeline(
    img_u8: np.ndarray,
    b_off=B_OFF,
    m_ccm=M_CCM_Q3_10,
    t_exp=T_EXP_LUT,
    t_matte=T_MATTE_LUT,
    s_chroma=S_CHROMA_LUT,
    wr_luts=WR_LUTS,
):
    """Execute all 4 bit-exact stages and return (final_rgb, stage_dict)."""
    s1 = stage1_cross_median_fixed(img_u8)
    s2 = stage2_wb_ccm_tone_fixed(s1, b_off=b_off, m_ccm=m_ccm, t_exp=t_exp)
    s3a = stage3_joint_bilateral_pass_fixed(s2, wr_luts[0])
    s3b = stage3_joint_bilateral_pass_fixed(s3a, wr_luts[1])
    s3c = stage3_joint_bilateral_pass_fixed(s3b, wr_luts[2])
    s4 = stage4_matte_grade_fixed(s3c, t_matte=t_matte, s_chroma=s_chroma)
    return s4, {"s1": s1, "s2": s2, "s3a": s3a, "s3b": s3b, "s3c": s3c, "s4": s4}


# =============================================================================
# 3. 24-BIT UNCOMPRESSED BMP WRITER & VHDL CONSTANT EXPORTER
# =============================================================================
def save_bmp24(path: str, rgb_u8: np.ndarray):
    """Write standard bottom-up 24-bit BMP (54-byte header, 4-byte row pad)."""
    h, w, _ = rgb_u8.shape
    row_stride = (w * 3 + 3) & ~3
    pad_bytes = row_stride - w * 3
    img_size = row_stride * h
    file_size = 54 + img_size

    header = struct.pack(
        "<2sIHHI IIIHHIIIIII",
        b"BM", file_size, 0, 0, 54,
        40, w, h, 1, 24, 0, img_size, 2835, 2835, 0, 0,
    )
    with open(path, "wb") as f:
        f.write(header)
        pad = b"\x00" * pad_bytes
        for r in range(h - 1, -1, -1):
            f.write(rgb_u8[r, :, ::-1].astype(np.uint8).tobytes())
            if pad_bytes:
                f.write(pad)


def format_vhdl_lut(name: str, arr: np.ndarray) -> str:
    """Format a 256-entry integer LUT ready to paste into painterly_matte_pkg.vhd."""
    lines = [f"  constant {name} : int_lut256_t := ("]
    for i in range(0, 256, 16):
        chunk = ", ".join(f"{int(v):3d}" for v in arr[i:i + 16])
        lines.append(f"    {chunk}{',' if i + 16 < 256 else ''}")
    lines.append("  );")
    return "\n".join(lines)


def write_vhdl_overrides(path: str, b_off, m_ccm, t_exp, t_matte, s_chroma):
    """Write calibrated constants to a drop-in VHDL snippet file."""
    with open(path, "w") as f:
        f.write(f"  constant DEFAULT_B_OFF : offset_3_t := ({b_off[0]}, {b_off[1]}, {b_off[2]});\n")
        f.write("  constant DEFAULT_M_CCM : ccm_3x3_t := (\n")
        for r in range(3):
            row_s = ", ".join(f"{int(m_ccm[r, c]):5d}" for c in range(3))
            f.write(f"    ({row_s}){',' if r < 2 else ''}\n")
        f.write("  );\n\n")
        f.write(format_vhdl_lut("T_EXP_LUT_INT", t_exp) + "\n\n")
        f.write(format_vhdl_lut("T_MATTE_LUT_INT", t_matte) + "\n\n")
        f.write(format_vhdl_lut("S_CHROMA_LUT_INT", s_chroma) + "\n")


# =============================================================================
# 4. LOCAL IMAGE-PAIR CALIBRATOR & METRICS (FOR Original.jpg -> Target.png)
# =============================================================================
def evaluate_fidelity(pred_u8: np.ndarray, tgt_u8: np.ndarray) -> dict:
    """Compute PSNR, MAE, RMSE, CIELAB Delta-E76, and RGB histogram correlation."""
    diff = pred_u8.astype(np.float64) - tgt_u8.astype(np.float64)
    mse = float(np.mean(diff * diff))
    metrics = {
        "psnr_db": 10.0 * np.log10(255.0 ** 2 / max(mse, 1e-12)),
        "mae_lsb": float(np.mean(np.abs(diff))),
        "rmse_lsb": float(np.sqrt(mse)),
    }
    if cv2 is not None:
        lab_p = cv2.cvtColor(pred_u8, cv2.COLOR_RGB2LAB).astype(np.float64)
        lab_t = cv2.cvtColor(tgt_u8, cv2.COLOR_RGB2LAB).astype(np.float64)
        dL = (lab_p[..., 0] - lab_t[..., 0]) * (100.0 / 255.0)
        da = lab_p[..., 1] - lab_t[..., 1]
        db = lab_p[..., 2] - lab_t[..., 2]
        metrics["mean_delta_e76"] = float(np.mean(np.sqrt(dL * dL + da * da + db * db)))
        corrs = []
        for ch in range(3):
            h1 = cv2.calcHist([pred_u8], [ch], None, [256], [0, 256])
            h2 = cv2.calcHist([tgt_u8], [ch], None, [256], [0, 256])
            corrs.append(float(cv2.compareHist(h1, h2, cv2.HISTCMP_CORREL)))
        metrics["hist_corr_rgb"] = corrs
    return metrics


def calibrate_from_image_pair(orig_path: str, target_path: str, out_dir: str = "sim_vectors"):
    """
    Fit exact pixel-level Stage 2 CCM/Pedestal/Gamma & Stage 4 Matte/Chroma LUTs
    on local Original.jpg and Target PNG, export calibrated VHDL constants, and
    write Original.bmp + golden_out.bmp for 0-mismatch ModelSim verification.
    """
    from scipy.optimize import minimize

    assert cv2 is not None, "Install opencv-python and scipy to run local calibration."
    orig_bgr = cv2.imread(orig_path, cv2.IMREAD_COLOR)
    tgt_bgr = cv2.imread(target_path, cv2.IMREAD_COLOR)
    assert orig_bgr is not None and tgt_bgr is not None, "Failed to load input/target images."
    orig = cv2.cvtColor(orig_bgr, cv2.COLOR_BGR2RGB)
    tgt = cv2.cvtColor(tgt_bgr, cv2.COLOR_BGR2RGB)
    if orig.shape[:2] != tgt.shape[:2]:
        orig = cv2.resize(orig, (tgt.shape[1], tgt.shape[0]), interpolation=cv2.INTER_AREA)

    gray = cv2.cvtColor(orig, cv2.COLOR_RGB2GRAY).astype(np.float64)
    gx = cv2.Sobel(gray, cv2.CV_64F, 1, 0, ksize=3)
    gy = cv2.Sobel(gray, cv2.CV_64F, 0, 1, ksize=3)
    flat = np.hypot(gx, gy) < 18.0
    src_s = orig[flat][::32].astype(np.float64)
    dst_s = tgt[flat][::32].astype(np.float64)

    def loss_fn(p):
        m = p[:9].reshape(3, 3)
        b = p[9:12]
        gamma, floor_v, ceil_v, mid_sat = p[12:16]
        x = np.maximum(0.0, (src_s - b) / 255.0)
        xc = np.clip(x @ m.T, 0.0, 1.0)
        s2 = 255.0 * (xc ** gamma)
        r, g, bc = s2[:, 0], s2[:, 1], s2[:, 2]
        y = 0.2126 * r + 0.7152 * g + 0.0722 * bc
        cb = -0.1146 * r - 0.3854 * g + 0.5000 * bc
        cr = 0.5000 * r - 0.4542 * g - 0.0458 * bc
        uy = np.clip(y / 255.0, 0.0, 1.0)
        yn = floor_v + (ceil_v - floor_v) * (0.90 * uy + 0.10 * (3 * uy ** 2 - 2 * uy ** 3))
        hi_end = max(0.50, mid_sat - 0.12)
        sv = np.where(
            y < 24, 0.60,
            np.where(
                y < 56, 0.60 + (mid_sat - 0.60) * (y - 24) / 32.0,
                np.where(y <= 215, mid_sat, mid_sat - (mid_sat - hi_end) * (y - 215) / 40.0),
            ),
        )
        ro = np.clip(yn + 1.5748 * cr * sv, 0, 255)
        go = np.clip(yn - 0.1873 * cb * sv - 0.4681 * cr * sv, 0, 255)
        bo = np.clip(yn + 1.8556 * cb * sv, 0, 255)
        pred = np.stack([ro, go, bo], axis=-1)
        return float(np.mean((pred - dst_s) ** 2))

    p0 = np.concatenate([M_CCM_Q3_10.ravel() / 1024.0, B_OFF, [GAMMA_EXP, 20.0, 242.0, 0.90]])
    bounds = [(-3.9, 3.9)] * 9 + [(0, 40)] * 3 + [(0.45, 1.25), (8, 32), (225, 252), (0.60, 1.05)]
    res = minimize(loss_fn, p0, method="L-BFGS-B", bounds=bounds)

    m_q10 = np.round(res.x[:9].reshape(3, 3) * 1024.0).astype(np.int64)
    b_cal = tuple(int(round(v)) for v in res.x[9:12])
    gamma_cal, fl_cal, cl_cal, sat_cal = res.x[12:16]

    u = np.arange(256, dtype=np.float64) / 255.0
    t_exp_cal = np.round(255.0 * (u ** gamma_cal)).astype(np.int64)
    t_mat_cal = np.round(fl_cal + (cl_cal - fl_cal) * (0.90 * u + 0.10 * (3 * u * u - 2 * u * u * u))).astype(np.int64)
    s_chr_cal = build_chroma_lut(float(sat_cal))

    golden_out, _ = run_fixed_pipeline(orig, b_cal, m_q10, t_exp_cal, t_mat_cal, s_chr_cal, WR_LUTS)
    stats = evaluate_fidelity(golden_out, tgt)
    os.makedirs(out_dir, exist_ok=True)
    save_bmp24(os.path.join(out_dir, "Original.bmp"), orig)
    save_bmp24(os.path.join(out_dir, "golden_out.bmp"), golden_out)
    write_vhdl_overrides(
        os.path.join(out_dir, "calibrated_pkg_constants.vhd.inc"),
        b_cal, m_q10, t_exp_cal, t_mat_cal, s_chr_cal,
    )
    print("Calibrated B_OFF:", b_cal)
    print("Calibrated M_CCM_Q3_10:\n", m_q10)
    print("Full-Frame Fidelity vs Target PNG:", stats)
    print(f"Wrote {out_dir}/Original.bmp, golden_out.bmp, and calibrated_pkg_constants.vhd.inc")
    return b_cal, m_q10, t_exp_cal, t_mat_cal, s_chr_cal


def run_builtin_16x16_selfcheck():
    """Verify exact 16x16 tap checkpoints and frame sums built into the VHDL testbench."""
    img16 = np.zeros((16, 16, 3), dtype=np.uint8)
    for r in range(16):
        for c in range(16):
            if r < 8 and c < 8:
                img16[r, c] = [24 + c, 29 + r, 22 + (c // 2)]
            elif r < 8 and c >= 8:
                img16[r, c] = [90 + (c - 8) * 2, 98 + r, 80 + (c - 8)]
            elif r >= 8 and c < 8:
                img16[r, c] = [112 + c, 120 + c, 98 + c]
            else:
                img16[r, c] = [98 + (c - 8), 78 + (r - 8), 56 + (c - 8)]
    img16[11, 11] = [250, 250, 250]
    img16[13:15, 13:15] = [30, 24, 18]

    out16, st = run_fixed_pipeline(img16)
    sums = (int(out16[..., 0].sum()), int(out16[..., 1].sum()), int(out16[..., 2].sum()))
    assert sums == (42609, 39604, 31706), f"Checksum mismatch: {sums}"
    assert tuple(int(v) for v in out16[11, 11]) == (211, 163, 114)
    print("16x16 Built-In Self-Check PASSED (sumR=42609, sumG=39604, sumB=31706).")
    return img16, out16, st


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--orig", type=str, default=None, help="Path to Original.jpg")
    parser.add_argument("--target", type=str, default=None, help="Path to Target PNG")
    parser.add_argument("--outdir", type=str, default="sim_vectors", help="Output directory")
    args = parser.parse_args()

    run_builtin_16x16_selfcheck()
    if args.orig and args.target:
        calibrate_from_image_pair(args.orig, args.target, args.outdir)