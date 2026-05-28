#!/usr/bin/env python3
"""
parse_cascade.py  --  OpenCV Haar cascade XML  ->  clean structured JSON.

Step 0(a) of the Haar build.  Reads haarcascade_frontalface_default.xml (the
24x24 BOOST / HAAR frontal-face cascade shipped with OpenCV) and flattens it
into a single self-contained JSON consumed by the rest of the toolchain:

    * the Python reference model  (the golden oracle for RTL verification), and
    * the $readmemh ROM exporter  (fills the per-stage StageRomQueue ROMs).

Why denormalize?
----------------
OpenCV stores every Haar feature ONCE in a shared <features> table and has each
weak classifier reference a feature by integer index.  Our hardware ROM queues
are per-stage and self-contained -- each queue holds the parameters of its own
weak classifiers and nothing else.  So we inline each feature's rectangles into
the weak classifier that uses it; no index-chasing survives into hardware.

Scope / assumptions (validated against frontalface_default):
    * featureType == HAAR (no LBP / HOG cascades)
    * no tilted (45-degree) features  -> upright integral image only
    * weak classifiers are depth-1 stumps (one feature, one threshold, 2 leaves)
"""

import argparse
import json
import os
import xml.etree.ElementTree as ET


def _floats(text):
    """Parse a whitespace-separated list of numbers (handles '3.' and '-1.')."""
    return [float(t) for t in text.split()]


def parse_cascade(xml_path):
    """Return a plain-dict representation of the OpenCV cascade at xml_path."""
    casc = ET.parse(xml_path).getroot().find("cascade")
    assert casc is not None, "no <cascade> element -- not an OpenCV cascade?"
    assert casc.findtext("featureType").strip() == "HAAR", "only HAAR supported"

    win_w = int(casc.findtext("width"))
    win_h = int(casc.findtext("height"))

    # ---- 1) shared feature table -------------------------------------------
    # Each feature is a list of (x, y, w, h, weight) rectangles in window coords.
    features = []
    for f in casc.find("features"):
        tilted = (f.findtext("tilted") or "0").strip() == "1"
        assert not tilted, "tilted (45-degree) features are not supported"
        rects = []
        for r in f.find("rects"):
            x, y, w, h, weight = _floats(r.text)
            rects.append({"x": int(x), "y": int(y),
                          "w": int(w), "h": int(h),
                          "weight": weight})
        features.append(rects)

    # ---- 2) stages -> weak classifiers (denormalized) ----------------------
    stages = []
    for st in casc.find("stages"):
        weaks = []
        for wc in st.find("weakClassifiers"):
            nodes = _floats(wc.findtext("internalNodes"))
            leaves = _floats(wc.findtext("leafValues"))
            # stump layout: [left_child, right_child, feature_idx, node_threshold]
            assert len(nodes) == 4, "expected a depth-1 stump (4 internalNodes)"
            assert len(leaves) == 2, "expected exactly 2 leaf values"
            feat_idx = int(nodes[2])
            weaks.append({
                "feature_idx": feat_idx,        # kept for traceability/debug
                "threshold":   nodes[3],
                "left_val":    leaves[0],
                "right_val":   leaves[1],
                "rects":       features[feat_idx],   # <-- inlined feature
            })
        stages.append({
            "stage_threshold":  float(st.findtext("stageThreshold")),
            "weak_classifiers": weaks,
        })

    return {
        "source":       os.path.basename(xml_path),
        "window":       {"width": win_w, "height": win_h},
        "num_stages":   len(stages),
        "num_features": len(features),
        "stages":       stages,
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--xml", required=True, help="path to haarcascade_*.xml")
    ap.add_argument("--out", required=True, help="output .json path")
    args = ap.parse_args()

    cascade = parse_cascade(args.xml)
    with open(args.out, "w") as fh:
        json.dump(cascade, fh, indent=2)

    n_weak = sum(len(s["weak_classifiers"]) for s in cascade["stages"])
    print("parsed %s" % cascade["source"])
    print("  window     : %dx%d" % (cascade["window"]["width"],
                                     cascade["window"]["height"]))
    print("  stages     : %d" % cascade["num_stages"])
    print("  features   : %d" % cascade["num_features"])
    print("  weak total : %d" % n_weak)
    print("  weak/stage : %s" % [len(s["weak_classifiers"]) for s in cascade["stages"]])
    print("  wrote      : %s (%.0f KB)" % (args.out, os.path.getsize(args.out) / 1024))


if __name__ == "__main__":
    main()
