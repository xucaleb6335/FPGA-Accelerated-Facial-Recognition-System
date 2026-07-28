#!/usr/bin/env python3
"""
haar_reference.py -- bit-exact Python reference (golden oracle) for the
hardware Haar face detector.

This is the single source of truth the RTL is verified against. It implements
the same fixed-point arithmetic the SystemVerilog datapath uses, so a
transaction that passes here must pass in hardware bit-for-bit.

Pipeline modeled (per 24x24 detection window):

    integral image  ->  per weak-classifier feature  ->  two-leaf stump
                    ->  stage leaf-sum vs stage threshold (early reject)
                    ->  face iff every stage passes

Fixed-point contract (matches the RTL and the ROM generator gen_stage_rom.py):

  * Pixels are 8-bit unsigned (0..255); the integral image is an exact integer
    prefix sum, so rectangle sums are exact integers.
  * A weak classifier's feature value is  sum_i( weight_i * rectSum_i ), an
    exact integer (weights are the small integers from the OpenCV XML).
  * The OpenCV node threshold is normalized per-window by the brightness/
    contrast factor  vnf = sqrt(area*sqsum - sum^2) = area*stddev.
      - FAITHFUL mode (use_variance=True): vnf computed per window.
      - HARDWARE-v1 mode (use_variance=False): vnf replaced by the fixed
        constant  K = area * NOMINAL_STDDEV,  so the node threshold can be
        pre-scaled to an integer at ROM-build time and hardware needs no
        squared integral image. Accurate under roughly even lighting.
    In both modes the per-window comparison is:  feature_val < threshold * vnf.
  * Leaf values and stage thresholds are quantized to Q16.16 signed integers
    (LEAF_FRAC_BITS = 16); the stage accumulator sums those integers.

References: see references.md (Viola & Jones 2001; OpenCV frontalface cascade).
"""

import argparse
import json
import math
import os

# ---- Fixed-point configuration (must match RTL + ROM generator) ------------
LEAF_FRAC_BITS  = 16                     # Q16.16 for leaves / stage sums
LEAF_SCALE      = 1 << LEAF_FRAC_BITS
NOMINAL_STDDEV  = 50                     # HARDWARE-v1 constant-contrast assumption
WIN             = 24                     # trained detector window (24x24)


def q_leaf(x):
    """Quantize a real leaf/threshold value to a Q16.16 signed integer."""
    return int(round(x * LEAF_SCALE))


# ---------------------------------------------------------------------------
# Cascade loading
# ---------------------------------------------------------------------------
def load_cascade(json_path):
    with open(json_path) as fh:
        casc = json.load(fh)
    assert casc["window"]["width"] == WIN and casc["window"]["height"] == WIN, \
        "reference assumes a 24x24 cascade"
    return casc


# ---------------------------------------------------------------------------
# Integral image + rectangle sum
# ---------------------------------------------------------------------------
def integral_image(win):
    """win[y][x], 24x24 of 8-bit pixels -> II[r][c], 25x25, zero row/col 0.

    II[r][c] = sum of win[i][j] for i < r, j < c.
    """
    h = len(win)
    w = len(win[0])
    ii = [[0] * (w + 1) for _ in range(h + 1)]
    for r in range(1, h + 1):
        row_acc = 0
        for c in range(1, w + 1):
            row_acc += win[r - 1][c - 1]
            ii[r][c] = ii[r - 1][c] + row_acc
    return ii


def rect_sum(ii, x, y, w, h):
    """Sum of pixels in rectangle [x, x+w) x [y, y+h) via 4 integral lookups."""
    return ii[y + h][x + w] - ii[y][x + w] - ii[y + h][x] + ii[y][x]


def window_stats(ii, sqii):
    """Return (pix_sum, pix_sqsum) over the whole 24x24 window."""
    pix_sum   = rect_sum(ii,   0, 0, WIN, WIN)
    pix_sqsum = rect_sum(sqii, 0, 0, WIN, WIN)
    return pix_sum, pix_sqsum


def integral_image_sq(win):
    """Integral image of squared pixels (for faithful variance normalization)."""
    sq = [[p * p for p in row] for row in win]
    return integral_image(sq)


# ---------------------------------------------------------------------------
# Weak classifier / stage / cascade evaluation
# ---------------------------------------------------------------------------
def feature_value(ii, weak):
    """Exact integer weighted rectangle sum for one weak classifier."""
    acc = 0
    for rc in weak["rects"]:
        acc += int(rc["weight"]) * rect_sum(ii, rc["x"], rc["y"], rc["w"], rc["h"])
    return acc


def eval_window(casc, win, use_variance=False, reduced_stages=None,
                nominal_stddev=NOMINAL_STDDEV):
    """Run the cascade on one 24x24 window.

    Returns (is_face, stages_passed, stage_sums_q) where stage_sums_q are the
    Q16.16 accumulated leaf sums (for golden-vector checking).
    """
    ii = integral_image(win)
    area = WIN * WIN

    if use_variance:
        sqii = integral_image_sq(win)
        psum, psqsum = window_stats(ii, sqii)
        variance = area * psqsum - psum * psum      # = area^2 * var  >= 0
        vnf = math.sqrt(variance) if variance > 0 else 1.0   # = area*stddev
    else:
        vnf = float(area * nominal_stddev)          # fixed contrast assumption

    stages = casc["stages"]
    if reduced_stages is not None:
        stages = stages[:reduced_stages]

    k_prescale = area * nominal_stddev
    stage_sums_q = []
    for si, stage in enumerate(stages):
        acc_q = 0
        for weak in stage["weak_classifiers"]:
            val = feature_value(ii, weak)
            # OpenCV stump: feature_val < threshold*vnf -> left leaf, else right.
            # Hardware-v1 (use_variance=False) uses the SAME integer prescaled
            # threshold the ROM bakes in, so RTL matches bit-for-bit.
            if use_variance:
                cross = val < weak["threshold"] * vnf
            else:
                cross = val < int(round(weak["threshold"] * k_prescale))
            leaf = weak["left_val"] if cross else weak["right_val"]
            acc_q += q_leaf(leaf)
        stage_sums_q.append(acc_q)
        stage_thr_q = q_leaf(stage["stage_threshold"])
        if acc_q < stage_thr_q:                     # stage reject -> not a face
            return False, si, stage_sums_q
    return True, len(stages), stage_sums_q


# ---------------------------------------------------------------------------
# Sliding-window scan over a centered region
# ---------------------------------------------------------------------------
def scan_region(casc, image, region_x0, region_y0, region_size=64, step=1,
                use_variance=False, reduced_stages=None):
    """Slide the 24x24 window across a region; return list of (x, y) hits.

    image[y][x] is the full frame; the region is [region_x0, region_x0+region_size).
    """
    hits = []
    last = region_size - WIN
    y = 0
    while y <= last:
        x = 0
        while x <= last:
            win = [row[region_x0 + x: region_x0 + x + WIN]
                   for row in image[region_y0 + y: region_y0 + y + WIN]]
            is_face, _, _ = eval_window(casc, win, use_variance, reduced_stages)
            if is_face:
                hits.append((x, y))
            x += step
        y += step
    return hits


# ---------------------------------------------------------------------------
# Golden-vector emitter for the RTL testbench
# ---------------------------------------------------------------------------
def dump_window_vectors(win, casc, out_dir, use_variance=False,
                        reduced_stages=None):
    """Write pixels.hex ($readmemh, row-major) and expected.txt for one window."""
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "pixels.hex"), "w") as fh:
        for row in win:
            for p in row:
                fh.write("%02x\n" % (p & 0xFF))
    is_face, npass, sums = eval_window(casc, win, use_variance, reduced_stages)
    with open(os.path.join(out_dir, "expected.txt"), "w") as fh:
        fh.write("is_face %d\n" % (1 if is_face else 0))
        fh.write("stages_passed %d\n" % npass)
        for i, s in enumerate(sums):
            fh.write("stage_sum_q %d %d\n" % (i, s))
    return is_face, npass, sums


# ---------------------------------------------------------------------------
# Self-test
# ---------------------------------------------------------------------------
def _brute_rect_sum(win, x, y, w, h):
    return sum(win[j][i] for j in range(y, y + h) for i in range(x, x + w))


def _self_test(casc):
    import random
    random.seed(1234)
    win = [[random.randint(0, 255) for _ in range(WIN)] for _ in range(WIN)]

    # 1) integral-image rectangle sums must equal brute-force sums.
    ii = integral_image(win)
    checks = [(0, 0, 24, 24), (3, 4, 12, 9), (6, 7, 12, 3), (10, 4, 4, 7),
              (0, 0, 1, 1), (23, 23, 1, 1), (5, 0, 10, 24)]
    for (x, y, w, h) in checks:
        got = rect_sum(ii, x, y, w, h)
        exp = _brute_rect_sum(win, x, y, w, h)
        assert got == exp, "rect_sum(%d,%d,%d,%d)=%d != %d" % (x, y, w, h, got, exp)
    print("  [ok] integral image rectangle sums exact (%d checks)" % len(checks))

    # 2) fixed-point cascade runs to completion on a flat-gray window and the
    #    faithful vs hardware-v1 paths are both well-defined.
    flat = [[128] * WIN for _ in range(WIN)]
    f_face, f_np, _ = eval_window(casc, flat, use_variance=True)
    v_face, v_np, _ = eval_window(casc, flat, use_variance=False)
    print("  [ok] flat-gray window: faithful rejects@stage=%d, v1 rejects@stage=%d"
          % (f_np, v_np))
    assert not f_face and not v_face, "a flat gray patch must not be a face"

    # 3) random window: cascade must early-reject (non-face) in a low stage.
    is_face, npass, sums = eval_window(casc, win, use_variance=False)
    print("  [ok] random window: is_face=%s, first-fail stage=%d, "
          "stage0 leaf-sum(Q16.16)=%d" % (is_face, npass, sums[0]))
    assert not is_face, "random noise must not classify as a face"

    print("  [ok] weak/stage counts: %s"
          % [len(s["weak_classifiers"]) for s in casc["stages"][:6]] + " ...")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--json", default=os.path.join(
        os.path.dirname(__file__), "..", "export", "cascade_frontalface.json"),
        help="parsed cascade JSON")
    ap.add_argument("--selftest", action="store_true",
                    help="run internal consistency checks")
    args = ap.parse_args()

    casc = load_cascade(args.json)
    print("loaded %s: %d stages, %d features"
          % (casc["source"], casc["num_stages"], casc["num_features"]))
    if args.selftest:
        _self_test(casc)
        print("SELFTEST PASSED")


if __name__ == "__main__":
    main()
