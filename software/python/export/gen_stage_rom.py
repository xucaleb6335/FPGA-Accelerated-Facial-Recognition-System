#!/usr/bin/env python3
"""
gen_stage_rom.py -- cascade JSON  ->  weak-classifier ROM ($readmemh) + SV pkg.

Consumes cascade_frontalface.json (produced by parse_cascade.py) and emits the
memory contents the hardware Haar detector reads at run time:

    weak_classifiers.hex   -- $readmemh image, one packed record per weak
                              classifier, streamed by the cascade sequencer.
    haar_cascade_rom_pkg.sv-- types + constants: record layout, per-stage weak
                              counts, quantized stage thresholds, ROM depth.

Fixed-point contract -- MUST match software/python/reference/haar_reference.py:

  * Node threshold is pre-scaled to an integer at build time:
        T_int = round(node_threshold * K),  K = area * NOMINAL_STDDEV
    so the hardware compares  feature_val < T_int  with no per-window variance
    normalization (the "hardware-v1" path of the reference). Rebuild with a
    different NOMINAL_STDDEV to retune contrast.
  * Leaf values and stage thresholds are Q16.16 signed.

Record bit layout (LSB-first; mirrored exactly by weak_rec_t in the SV pkg):

    rect0 [ 22:  0]  {weight[2:0], h[4:0], w[4:0], y[4:0], x[4:0]}
    rect1 [ 45: 23]  (same sub-layout)
    rect2 [ 68: 46]  (weight 0 for 2-rect features -> contributes nothing)
    threshold [100: 69]  signed 32-bit  (T_int)
    left_val  [132:101]  signed 32-bit  Q16.16
    right_val [164:133]  signed 32-bit  Q16.16
    last_in_stage [165]  1 = final weak classifier of its stage
"""

import argparse
import json
import os

# ---- Fixed-point contract (keep in sync with haar_reference.py) ------------
LEAF_FRAC_BITS = 16
LEAF_SCALE     = 1 << LEAF_FRAC_BITS
NOMINAL_STDDEV = 50
WIN            = 24
AREA           = WIN * WIN

# ---- Field widths ----------------------------------------------------------
COORD_BITS  = 5      # x,y,w,h  (0..24)
WEIGHT_BITS = 3      # signed; values are {-1, 2, 3}
RECT_BITS   = 4 * COORD_BITS + WEIGHT_BITS          # 23
THR_BITS    = 32     # signed T_int
LEAF_BITS   = 32     # signed Q16.16
REC_BITS    = 3 * RECT_BITS + 3 * 32 + 1            # 166


def _twos(val, bits):
    """Two's-complement representation of a signed int in `bits` bits."""
    return val & ((1 << bits) - 1)


def _pack_rect(r):
    x = _twos(int(r["x"]), COORD_BITS)
    y = _twos(int(r["y"]), COORD_BITS)
    w = _twos(int(r["w"]), COORD_BITS)
    h = _twos(int(r["h"]), COORD_BITS)
    wt = _twos(int(r["weight"]), WEIGHT_BITS)
    return (x
            | (y << 5)
            | (w << 10)
            | (h << 15)
            | (wt << 20))


def _pack_record(weak, last_in_stage, k):
    rects = weak["rects"]
    r0 = _pack_rect(rects[0])
    r1 = _pack_rect(rects[1])
    r2 = _pack_rect(rects[2]) if len(rects) >= 3 else 0   # weight 0 -> no effect

    t_int = int(round(weak["threshold"] * k))
    left  = int(round(weak["left_val"]  * LEAF_SCALE))
    right = int(round(weak["right_val"] * LEAF_SCALE))

    word = (r0
            | (r1 << 23)
            | (r2 << 46)
            | (_twos(t_int, THR_BITS) << 69)
            | (_twos(left,  LEAF_BITS) << 101)
            | (_twos(right, LEAF_BITS) << 133)
            | ((1 if last_in_stage else 0) << 165))
    return word


def generate(casc, outdir, reduced=None, nominal_stddev=NOMINAL_STDDEV,
             hexref=None):
    k = AREA * nominal_stddev
    stages = casc["stages"]
    if reduced is not None:
        stages = stages[:reduced]

    os.makedirs(outdir, exist_ok=True)
    # Path embedded in the package for StageRom's $readmemh (relative to the
    # sim working directory = repo root).
    if hexref is None:
        hexref = "sim/vectors/weak_classifiers.hex"
    hex_digits = (REC_BITS + 3) // 4

    records = []
    stage_weak_count = []
    stage_thresh_q = []
    for st in stages:
        weaks = st["weak_classifiers"]
        stage_weak_count.append(len(weaks))
        stage_thresh_q.append(int(round(st["stage_threshold"] * LEAF_SCALE)))
        for i, weak in enumerate(weaks):
            last = (i == len(weaks) - 1)
            records.append(_pack_record(weak, last, k))

    # ---- weak_classifiers.hex --------------------------------------------
    hex_path = os.path.join(outdir, "weak_classifiers.hex")
    with open(hex_path, "w") as fh:
        fh.write("// weak-classifier ROM: %d records x %d bits "
                 "(K=%d, nominal_stddev=%d)\n"
                 % (len(records), REC_BITS, k, nominal_stddev))
        for w in records:
            fh.write(("%0*x\n" % (hex_digits, w)))

    # ---- haar_cascade_rom_pkg.sv -----------------------------------------
    pkg_path = os.path.join(outdir, "haar_cascade_rom_pkg.sv")
    _emit_pkg(pkg_path, len(records), len(stages), stage_weak_count,
              stage_thresh_q, k, nominal_stddev, reduced, hexref)

    total_bits = len(records) * REC_BITS
    m10k = (total_bits + 10239) // 10240
    print("wrote %s" % hex_path)
    print("wrote %s" % pkg_path)
    print("  stages          : %d%s"
          % (len(stages), "" if reduced is None else " (REDUCED)"))
    print("  weak classifiers : %d" % len(records))
    print("  record width     : %d bits (%d hex digits)" % (REC_BITS, hex_digits))
    print("  ROM size         : %d bits ~ %d M10K blocks" % (total_bits, m10k))
    print("  K (thr prescale) : %d  (area=%d * nominal_stddev=%d)"
          % (k, AREA, nominal_stddev))
    return hex_path, pkg_path


def _emit_pkg(path, total_weak, n_stages, weak_count, thresh_q, k,
              nominal_stddev, reduced, hexref):
    addr_bits = max(1, (total_weak - 1).bit_length())
    stage_bits = max(1, (n_stages - 1).bit_length())

    lines = []
    lines.append("// AUTO-GENERATED by software/python/export/gen_stage_rom.py")
    lines.append("// Do not edit by hand. Regenerate from cascade_frontalface.json.")
    lines.append("// Fixed-point contract matches "
                 "software/python/reference/haar_reference.py.")
    lines.append("`ifndef HAAR_CASCADE_ROM_PKG_SV")
    lines.append("`define HAAR_CASCADE_ROM_PKG_SV")
    lines.append("")
    lines.append("package haar_cascade_rom_pkg;")
    lines.append("")
    lines.append("    localparam int N_STAGES     = %d;" % n_stages)
    lines.append("    localparam int TOTAL_WEAK   = %d;" % total_weak)
    lines.append("    localparam int WC_ADDR_BITS = %d;" % addr_bits)
    lines.append("    localparam int STAGE_BITS   = %d;" % stage_bits)
    lines.append("    localparam int REC_BITS     = %d;" % REC_BITS)
    lines.append("    localparam int COORD_BITS   = %d;" % COORD_BITS)
    lines.append("    localparam int LEAF_FRAC    = %d;" % LEAF_FRAC_BITS)
    lines.append("    localparam int K_PRESCALE   = %d;" % k)
    lines.append("    localparam int NOMINAL_STDDEV = %d;" % nominal_stddev)
    lines.append("    localparam bit REDUCED      = %d;"
                 % (0 if reduced is None else 1))
    lines.append("")
    lines.append("    // Path to the $readmemh image (relative to the sim CWD).")
    lines.append("    localparam string WC_INIT_FILE = \"%s\";" % hexref)
    lines.append("")
    lines.append("    // One Haar rectangle: {weight, h, w, y, x} (x at LSB).")
    lines.append("    typedef struct packed {")
    lines.append("        logic signed [%d:0] weight;" % (WEIGHT_BITS - 1))
    lines.append("        logic        [%d:0] h;" % (COORD_BITS - 1))
    lines.append("        logic        [%d:0] w;" % (COORD_BITS - 1))
    lines.append("        logic        [%d:0] y;" % (COORD_BITS - 1))
    lines.append("        logic        [%d:0] x;" % (COORD_BITS - 1))
    lines.append("    } rect_t;")
    lines.append("")
    lines.append("    // One weak classifier (depth-1 stump), rect0 at LSB end.")
    lines.append("    typedef struct packed {")
    lines.append("        logic               last_in_stage;")
    lines.append("        logic signed [31:0] right_val;   // Q16.16")
    lines.append("        logic signed [31:0] left_val;    // Q16.16")
    lines.append("        logic signed [31:0] threshold;   // T_int = round(thr*K)")
    lines.append("        rect_t              rect2;")
    lines.append("        rect_t              rect1;")
    lines.append("        rect_t              rect0;")
    lines.append("    } weak_rec_t;")
    lines.append("")
    lines.append("    // Per-stage thresholds, Q16.16 signed (function form: iverilog")
    lines.append("    // rejects '{...} unpacked-array localparams -- see sv-style rules).")
    lines.append("    function automatic logic signed [31:0] stage_thresh_q(input int s);")
    lines.append("        case (s)")
    for i, t in enumerate(thresh_q):
        lines.append("            %d: stage_thresh_q = 32'sh%08x;" % (i, t & 0xFFFFFFFF))
    lines.append("            default: stage_thresh_q = 32'sd0;")
    lines.append("        endcase")
    lines.append("    endfunction")
    lines.append("")
    lines.append("    // Per-stage weak-classifier counts (for reference / assertions).")
    lines.append("    function automatic int stage_weak_count(input int s);")
    lines.append("        case (s)")
    for i, c in enumerate(weak_count):
        lines.append("            %d: stage_weak_count = %d;" % (i, c))
    lines.append("            default: stage_weak_count = 0;")
    lines.append("        endcase")
    lines.append("    endfunction")
    lines.append("")
    lines.append("endpackage")
    lines.append("")
    lines.append("`endif")
    with open(path, "w") as fh:
        fh.write("\n".join(lines) + "\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    here = os.path.dirname(__file__)
    ap.add_argument("--json", default=os.path.join(here, "cascade_frontalface.json"))
    ap.add_argument("--outdir", default=os.path.join(here, "..", "..", "..",
                                                     "sim", "vectors"))
    ap.add_argument("--reduced", type=int, default=None,
                    help="emit only the first N stages (bring-up)")
    ap.add_argument("--nominal-stddev", type=int, default=NOMINAL_STDDEV)
    ap.add_argument("--hexref", default=None,
                    help="path StageRom loads via $readmemh (relative to sim CWD)")
    args = ap.parse_args()

    with open(args.json) as fh:
        casc = json.load(fh)
    generate(casc, os.path.normpath(args.outdir), args.reduced,
             args.nominal_stddev, args.hexref)


if __name__ == "__main__":
    main()
