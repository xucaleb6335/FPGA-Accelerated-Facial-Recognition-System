#!/usr/bin/env python3
"""
gen_window_vector.py -- end-to-end golden vector for tb_detector.sv.

Emits a 24x24 window as a frame image plus the reference cascade result, so the
RTL detector core can be checked for the same face decision AND the same
rejection stage (a much stronger check than "both say not-a-face").

    sim/vectors/window/frame.hex     576 pixels, row-major (y*24 + x)
    sim/vectors/window/expected.hex  line0 = is_face, line1 = stage_reached
"""
import argparse
import os

import haar_reference as ref


def lcg_window(seed):
    w = [[0] * ref.WIN for _ in range(ref.WIN)]
    s = seed & 0x7FFFFFFF
    for y in range(ref.WIN):
        for x in range(ref.WIN):
            s = (1103515245 * s + 12345) & 0x7FFFFFFF
            w[y][x] = s % 256
    return w


def main():
    ap = argparse.ArgumentParser()
    here = os.path.dirname(__file__)
    ap.add_argument("--json", default=os.path.join(
        here, "..", "export", "cascade_frontalface.json"))
    ap.add_argument("--outdir", default=os.path.join(
        here, "..", "..", "..", "sim", "vectors", "window"))
    args = ap.parse_args()

    casc = ref.load_cascade(args.json)

    # Pick a seed whose window reaches a deep-ish stage for good coverage.
    best = None
    for seed in range(1, 200):
        win = lcg_window(seed)
        is_face, npass, _ = ref.eval_window(casc, win, use_variance=False)
        if best is None or npass > best[1]:
            best = (seed, npass, is_face, win)
        if npass >= 4:
            break
    seed, npass, is_face, win = best
    stage_reached = (casc["num_stages"] - 1) if is_face else npass

    os.makedirs(args.outdir, exist_ok=True)
    with open(os.path.join(args.outdir, "frame.hex"), "w") as fh:
        for y in range(ref.WIN):
            for x in range(ref.WIN):
                fh.write("%02x\n" % (win[y][x] & 0xFF))
    with open(os.path.join(args.outdir, "expected.hex"), "w") as fh:
        fh.write("%02x\n" % (1 if is_face else 0))
        fh.write("%02x\n" % stage_reached)

    print("window seed=%d: is_face=%d, rejects/ends at stage=%d"
          % (seed, is_face, stage_reached))
    print("wrote frame.hex (576) + expected.hex to %s" % os.path.normpath(args.outdir))


if __name__ == "__main__":
    main()
