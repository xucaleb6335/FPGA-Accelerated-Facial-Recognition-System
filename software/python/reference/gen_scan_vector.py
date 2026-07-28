#!/usr/bin/env python3
"""
gen_scan_vector.py -- golden vector for tb_scanner.sv (FaceScanner sweep).

Builds a 64x64 frame with a window that PASSES a reduced N-stage cascade placed
at the top-left, and flat gray (which rejects at stage 0) everywhere else. This
exercises both scanner outcomes: `detected` must go high, and the winning
position must match. Uses the reduced cascade so a plain noise window can pass
all stages (a real face image isn't available in this environment).

    sim/vectors/window/scan_frame.hex   4096 pixels, row-major (y*64 + x)
    sim/vectors/window/scan_expected.hex  detected, hit_x, hit_y
"""
import argparse
import os

import haar_reference as ref
from gen_window_vector import lcg_window

FRAME = 64


def main():
    ap = argparse.ArgumentParser()
    here = os.path.dirname(__file__)
    ap.add_argument("--json", default=os.path.join(
        here, "..", "export", "cascade_frontalface.json"))
    ap.add_argument("--stages", type=int, default=5)
    ap.add_argument("--step", type=int, default=8)
    ap.add_argument("--outdir", default=os.path.join(
        here, "..", "..", "..", "sim", "vectors", "window"))
    args = ap.parse_args()

    casc = ref.load_cascade(args.json)

    # Flat background + a passing window at (0,0).
    frame = [[128] * FRAME for _ in range(FRAME)]
    passwin = lcg_window(1)                       # passes >5 stages (see tb_detector)
    for y in range(ref.WIN):
        for x in range(ref.WIN):
            frame[y][x] = passwin[y][x]

    # Replicate the scanner's raster sweep to predict detected + winning hit.
    pos_max = FRAME - ref.WIN
    detected, hit_x, hit_y = 0, 0, 0
    hits = []
    y = 0
    while y <= pos_max:
        x = 0
        while x <= pos_max:
            win = [row[x:x + ref.WIN] for row in frame[y:y + ref.WIN]]
            is_face, _, _ = ref.eval_window(casc, win, use_variance=False,
                                            reduced_stages=args.stages)
            if is_face:
                detected, hit_x, hit_y = 1, x, y       # last hit in raster order wins
                hits.append((x, y))
            x += args.step
        y += args.step

    os.makedirs(args.outdir, exist_ok=True)
    with open(os.path.join(args.outdir, "scan_frame.hex"), "w") as fh:
        for yy in range(FRAME):
            for xx in range(FRAME):
                fh.write("%02x\n" % (frame[yy][xx] & 0xFF))
    with open(os.path.join(args.outdir, "scan_expected.hex"), "w") as fh:
        fh.write("%02x\n%02x\n%02x\n" % (detected, hit_x, hit_y))

    print("reduced %d-stage scan, step=%d: detected=%d, hits=%s, winning=(%d,%d)"
          % (args.stages, args.step, detected, hits, hit_x, hit_y))


if __name__ == "__main__":
    main()
