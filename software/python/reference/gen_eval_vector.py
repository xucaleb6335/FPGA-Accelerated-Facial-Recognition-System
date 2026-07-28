#!/usr/bin/env python3
"""
gen_eval_vector.py -- golden vectors for the WeakClassifierEval RTL unit test.

Builds a deterministic 24x24 window, computes its 25x25 integral image, picks a
real weak classifier from the cascade, and emits everything tb_weak_eval.sv
needs to check the RTL against this reference bit-for-bit:

    sim/vectors/eval/ii.hex       625 integral-image words (row-major, 25x25)
    sim/vectors/eval/record.hex   the chosen weak classifier, packed (weak_rec_t)
    sim/vectors/eval/expected.hex  expected leaf value (Q16.16, 32-bit two's-comp)

The comparison uses the *integer* pre-scaled threshold T_int = round(thr*K),
exactly as baked into the ROM, so RTL and reference agree with no rounding gap.
"""
import argparse
import os
import sys

import haar_reference as ref

# Reuse the exact ROM bit-packing so RTL and reference share one layout.
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "export"))
import gen_stage_rom as rom


def build_window():
    """Deterministic pseudo-random 24x24 window (no numpy dependency)."""
    w = [[0] * ref.WIN for _ in range(ref.WIN)]
    s = 12345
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
    ap.add_argument("--wc", type=int, default=0, help="global weak-classifier index")
    ap.add_argument("--outdir", default=os.path.join(
        here, "..", "..", "..", "sim", "vectors", "eval"))
    args = ap.parse_args()

    casc = ref.load_cascade(args.json)
    win = build_window()
    ii = ref.integral_image(win)          # 25x25

    # Flatten the chosen weak classifier out of the stage list.
    flat = [w for st in casc["stages"] for w in st["weak_classifiers"]]
    weak = flat[args.wc]

    K = rom.AREA * rom.NOMINAL_STDDEV
    word = rom._pack_record(weak, last_in_stage=False, k=K)
    t_int = int(round(weak["threshold"] * K))
    fval = ref.feature_value(ii, weak)
    leaf = weak["left_val"] if fval < t_int else weak["right_val"]
    leaf_q = int(round(leaf * ref.LEAF_SCALE))

    os.makedirs(args.outdir, exist_ok=True)
    with open(os.path.join(args.outdir, "ii.hex"), "w") as fh:
        for r in range(ref.WIN + 1):
            for c in range(ref.WIN + 1):
                fh.write("%05x\n" % (ii[r][c] & 0xFFFFF))
    with open(os.path.join(args.outdir, "record.hex"), "w") as fh:
        fh.write("%042x\n" % word)
    with open(os.path.join(args.outdir, "expected.hex"), "w") as fh:
        fh.write("%08x\n" % (leaf_q & 0xFFFFFFFF))

    print("eval vector: wc=%d  feature_val=%d  T_int=%d  leaf=%.5f  leaf_q=%d"
          % (args.wc, fval, t_int, leaf, leaf_q))
    print("wrote ii.hex (625), record.hex, expected.hex to %s"
          % os.path.normpath(args.outdir))


if __name__ == "__main__":
    main()
