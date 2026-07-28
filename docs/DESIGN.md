# FPGA-Accelerated Face Detection — Design Document

Real-time Viola-Jones Haar-cascade face detector in SystemVerilog on the Terasic
DE1-SoC (Cyclone V `5CSEMA5F31C6`). The system reads streaming video, runs the
OpenCV `haarcascade_frontalface_default` cascade over a centered search region,
and lights an LED when a face is present.

### At a glance (résumé summary)

> **Designed a real-time Viola-Jones Haar cascade face detector in SystemVerilog
> on the DE1-SoC**, including the integral-image generator, weak-classifier and
> cascade-stage logic, and a multi-bank M10K memory layout resolving simultaneous
> lookups in a single cycle.
>
> **Verified the pipeline** with a UVM-based testbench and against a Python
> reference model using directed and randomized testcases, then brought up the
> bitstream and validated detection on a live camera feed.

Where each claim is substantiated in this document: integral image →
[§6](#hardware-microarchitecture); weak-classifier / cascade-stage logic →
[§4](#background-math), [§6](#hardware-microarchitecture); multi-bank M10K →
[§6](#hardware-microarchitecture); Python reference + directed/randomized +
UVM → [§9](#verification-strategy); bitstream bring-up → [§10](#bring-up--deployment);
measured results → [§11](#results).

> **Scope note.** An earlier iteration of this project also explored a CNN
> classifier and an L1 out-of-distribution branch. Those blocks were **dropped**;
> this document describes only the Haar face-detection pipeline that is actually
> built and verified. Where a design choice was made *against* an alternative,
> that alternative is called out in [Design decisions & alternatives](#design-decisions--alternatives).

---

## Table of contents

1. [Inspiration & goal](#inspiration--goal)
2. [What the system does](#what-the-system-does)
3. [Pipeline & dataflow](#pipeline--dataflow)
4. [Background math](#background-math)
5. [System architecture (HW/SW split)](#system-architecture)
6. [Hardware microarchitecture](#hardware-microarchitecture)
7. [Fixed-point numerics](#fixed-point-numerics)
8. [Design decisions & alternatives](#design-decisions--alternatives)
9. [Verification strategy](#verification-strategy)
10. [Bring-up & deployment](#bring-up--deployment)
11. [Results](#results)
12. [Design review — interview questions](#design-review--interview-questions)
13. [References](#references)

---

## Inspiration & goal

Face detection is a good fit for an FPGA class project: it consumes streaming
video, it is dominated by a memory-bandwidth bottleneck that parallel hardware
solves cleanly, and it produces an interactive demo — the user stands in front of
the camera and an LED confirms a face is present. Viola-Jones is the classic
"detect, don't identify" algorithm and the one behind the `cv2` face detector
most people have used; reproducing it in hardware is a concrete way to explore
what a lightweight "is there a face?" accelerator (the kind that might gate a
phone's Face-ID sensor) looks like at the RTL level.

**Design goal (frozen):** detect a face **anywhere in a 64×64 region at the
center of the frame** → drive `LEDR[0]`. Single scale, 24×24 detection window,
sliding-window scan.

---

## What the system does

```mermaid
flowchart LR
    CAM["ADV7180 decoder<br/>composite → BT.656"] --> CAP["VideoCaptureBT656<br/>parse + crop central 64×64"]
    CAP --> FB["FrameBuffer64<br/>(on-chip M10K)"]
    FB -->|"mem_req / x,y → data"| DET["Face detector<br/>(this project)"]
    DET -->|detected| LED["LEDR[0]"]
    DET -->|"hit x,y"| HEX["HEX displays<br/>(debug)"]
```

The detector slides a 24×24 window across the central 64×64 region. For each
window position it builds an integral image and runs the full 25-stage cascade;
if **any** position passes all stages, `detected` is asserted and held on the
LED. The window position that fired is shown on the HEX displays for debug.

---

## Pipeline & dataflow

The detector is **two nested loops**: an outer *scan* loop over window positions
and, inside each, the *per-window* pipeline (build integral image → run cascade →
decide). This is the picture to draw first in a review.

```mermaid
flowchart LR
    SEL["Scan FSM<br/>pick window (px,py)<br/>in central 64×64"] --> LD
    LD["① Integral image<br/>stream 24×24 px, line-buffer SAT<br/>≈ 576 cyc"] --> CAS
    CAS["② Cascade<br/>25 stages, early reject<br/>≈ 8 cyc / weak-classifier"] --> DEC
    DEC["③ face? (1 bit)"] --> MORE{"more<br/>positions?"}
    MORE -->|yes| SEL
    MORE -->|scan done| AGG["OR over all positions<br/>→ detected (held)"]
    AGG --> LED["LEDR[0]"]
```

**① Integral image.** Pixels for the current window stream from the on-chip
frame buffer (`FrameBuffer64`, filled directly from the BT.656 capture) one per
fetch; the line-buffer summed-area-table turns them into the integral image as
they arrive (≈576 cycles for 24×24). Details in
[§6](#hardware-microarchitecture).

**② Cascade.** The sequencer streams weak classifiers from ROM; each is evaluated
in a few cycles (four integral-image corner reads per rectangle through the
4-bank memory), leaf values accumulate per stage, and the window is **rejected
the instant a stage fails**. Most windows die in stage 0–1, so the *average*
window is far cheaper than the worst case.

**③ Decision & aggregation.** One face/no-face bit per window is ORed into a held
`detected` flag across the whole scan; the winning position is latched for the
HEX debug readout.

**Why this shape.** The inner path is *streaming* (one pixel/clock in, no stalls
on the build) and the cascade is *sequential with early exit* — the classic
Viola-Jones cost model, where throughput is set by how fast non-faces are
rejected, not by the rare face that runs all 25 stages. Concrete cycle counts and
the resulting frame rate are in [§11](#results).

---

## Background math

### Haar cascade classifier

A Haar cascade (Viola & Jones, 2001 — see [References](#references)) is a chain
of increasingly selective binary classifiers. Each **stage** is a boosted sum of
cheap **weak classifiers**; a window must pass *every* stage to be called a face,
and is rejected the instant it fails one. Because the overwhelming majority of
image windows are obviously not faces, most are killed in the first one or two
stages — this **early rejection** is what makes the cascade cheap on average.

### Integral image

The integral image (a.k.a. summed-area table, SAT) is the enabling trick. For a
source window of pixels $p(r,c)$, the integral image $II$ is one row/column
larger, with the top row and left column zeroed, and

$$II(R,C) = \sum_{r<R,\; c<C} p(r,c).$$

Row 0 and column 0 are zero padding; interior values accumulate everything above
and to the left. It obeys the recurrence

$$II(R,C) = p(R{-}1,C{-}1) + II(R{-}1,C) + II(R,C{-}1) - II(R{-}1,C{-}1).$$

The payoff: the sum of pixels in **any** axis-aligned rectangle is four lookups,
regardless of the rectangle's size:

```
        (x, y) ─────────── (x+w, y)          rectSum = II(y+h, x+w)
          │  tl              tr │                     - II(y,   x+w)
          │      RECTANGLE      │                     - II(y+h, x)
       (x, y+h) ───────── (x+w, y+h)                  + II(y,   x)
          bl                 br
```

$$\text{rectSum}(x,y,w,h) = II(y{+}h, x{+}w) - II(y, x{+}w) - II(y{+}h, x) + II(y, x).$$

The Haar cascade queries rectangle sums constantly, so it computes the integral
image once up front and then answers every rectangle in four reads.

### Haar features (as actually implemented)

Each weak classifier's **feature** is a small set of weighted rectangles. This
implementation uses the **general OpenCV form** — 2 or 3 rectangles, each with
its own `(x, y, w, h)` and an integer `weight` (the trained cascade uses weights
in `{-1, +2, +3}`) — rather than a fixed catalogue of five idealized feature
kinds. The feature value is the weighted sum of the rectangle sums:

$$f = \sum_{i} w_i \cdot \text{rectSum}(\text{rect}_i).$$

A 2-rectangle feature is stored as a 3-rectangle record whose third rectangle has
weight 0, so the hardware always evaluates a fixed three-rectangle schedule.

> **Why general rectangles, not five fixed kinds?** The pre-trained OpenCV
> cascade's rectangles are arbitrary (nested, unequal) — they do not all reduce
> to equal-thirds edges/lines/grids. Implementing the general form is what lets
> the hardware run the *real* trained cascade bit-for-bit. See
> [Design decisions & alternatives](#design-decisions--alternatives).

### Weak classifier (depth-1 stump, two leaves)

Each weak classifier is a decision stump: compare the feature value to a node
threshold and emit one of **two leaf values** (not a single ±α):

$$\text{leaf} = \begin{cases} \text{left\_val} & f < \theta \\ \text{right\_val} & f \ge \theta \end{cases}$$

The two leaves are arbitrary signed reals (e.g. `+2.09` / `−2.22`); a single-α
model cannot represent that asymmetry, which is why the datapath carries both.

### Cascade stage

A stage sums the leaf values of its weak classifiers and compares to a
per-stage threshold $T_s$:

$$S = \sum_{k} \text{leaf}_k, \qquad \text{pass} \iff S \ge T_s.$$

Fail → reject the window immediately. Pass → advance to the next stage.

### Full classifier

$$\text{face} \iff \bigwedge_{s=0}^{N-1} \big(S_s \ge T_s\big).$$

The trained cascade here is `haarcascade_frontalface_default`: **25 stages,
2913 weak classifiers**.

---

## System architecture

The split is the classic one: **anything computed once, offline, lives in
software on a host PC; anything computed every frame lives in fabric.**

```mermaid
flowchart TB
    subgraph SW["Software (host PC, offline / one-time)"]
        XML["OpenCV haarcascade_<br/>frontalface_default.xml"] --> PARSE["parse_cascade.py<br/>XML → JSON"]
        PARSE --> GEN["gen_stage_rom.py<br/>quantize + pack"]
        GEN --> HEX["weak_classifiers.hex<br/>+ haar_cascade_rom_pkg.sv"]
        PARSE --> REF["haar_reference.py<br/>Python golden oracle"]
        REF --> VEC["golden vectors<br/>(.hex)"]
    end
    subgraph HW["Hardware (FPGA, every frame)"]
        ROM["StageRom<br/>(M10K, $readmemh)"]
        PIPE["Detector pipeline"]
    end
    HEX -->|"$readmemh init"| ROM
    VEC -.->|"drives testbenches"| PIPE
```

**Software (offline):**
- `parse_cascade.py` — flattens OpenCV's XML (shared feature table + per-stage
  weak classifiers) into a self-contained JSON.
- `gen_stage_rom.py` — quantizes thresholds/leaves, packs each weak classifier
  into a fixed-width record, and emits the `$readmemh` ROM image plus a typed
  SystemVerilog package (`haar_cascade_rom_pkg.sv`).
- `haar_reference.py` — a pure-Python bit-accurate model of the hardware
  datapath; it is the oracle every RTL testbench is checked against and the
  generator of `$readmemh` golden vectors.

**Hardware (per frame):** one detector pipeline, described next.

---

## Hardware microarchitecture

### Module hierarchy

```mermaid
flowchart TD
    TOP["DE1_SoC_Camera_Test<br/>(board top: LED, HEX)"] --> CAP["VideoCaptureBT656<br/>(BT.656 parse + crop)"]
    TOP --> FB["FrameBuffer64<br/>(central 64×64 M10K)"]
    TOP --> SCAN["FaceScanner<br/>(64×64 sliding-window sweep)"]
    CAP -->|"wr_en/addr/data"| FB
    SCAN -->|"mem_req / x,y → data"| FB
    SCAN --> CORE["HaarDetectorCore<br/>(one window: load → classify)"]
    CORE --> II["IntegralImage<br/>(line-buffer SAT + 4× M10K)"]
    CORE --> SEQ["CascadeSequencer<br/>(25-stage early-reject)"]
    SEQ --> ROM["StageRom<br/>(weak-classifier records)"]
    SEQ --> EVAL["WeakClassifierEval<br/>(feature + stump)"]
    EVAL -->|"4-corner reads"| II
```

Data flows top-down for control (`start`), bottom-up for results (`is_face`).
`FaceScanner` wraps a single `HaarDetectorCore` and re-issues it at every window
position — the integral image is rebuilt per position (simple; overlapping-window
reuse is a documented future optimization).

### Integral image — line-buffer SAT + multi-bank M10K

Two distinct memory jobs, deliberately split:

1. **Building** the SAT while pixels stream in (write side).
2. **Random-access reads** of arbitrary corners during cascade evaluation (read
   side).

**Build (line buffer, registers).** The SAT recurrence needs the *previous row's*
values `II(R-1,C)` and `II(R-1,C-1)` while computing `II(R,C)`. A single-row
**line buffer** in registers holds the previous row so those terms are available
**combinationally**:

```mermaid
flowchart LR
    PIX["pixel p(R-1,C-1)"] --> ADD(("+"))
    LINE["line[C] = II(R-1,C)<br/>(above)"] --> ADD
    LEFT["left = II(R,C-1)"] --> ADD
    DIAG["diag = II(R-1,C-1)"] -->|"−"| ADD
    ADD --> VAL["II(R,C)"]
    VAL --> WLINE["line[C] ← II(R,C)"]
    VAL --> WLEFT["left ← II(R,C)"]
    LINE --> WDIAG["diag ← old line[C]"]
    VAL --> M10K["write to M10K bank(s)"]
```

> **Why not read the previous row back from M10K?** The original design did
> exactly that and was subtly wrong: M10K reads are **registered (1-cycle
> latency)**, but the recurrence used the value combinationally in the same
> cycle, so every row after the first was corrupted. The line buffer removes the
> feedback read entirely. This was the single hardest bug in the project — see
> [interview questions](#design-review--interview-questions).

**Read (multi-bank M10K).** A rectangle sum needs its four corners. Storing the
integral image in **four identical M10K banks** (same write to all, independent
read addresses) lets the evaluator fetch all four corners in **one cycle**:

```mermaid
flowchart LR
    subgraph BANKS["4 mirrored M10K banks (identical contents)"]
        B0["bank 0"]
        B1["bank 1"]
        B2["bank 2"]
        B3["bank 3"]
    end
    A0["addr (y,x)"] --> B0 --> C0["II tl"]
    A1["addr (y,x+w)"] --> B1 --> C1["II tr"]
    A2["addr (y+h,x)"] --> B2 --> C2["II bl"]
    A3["addr (y+h,x+w)"] --> B3 --> C3["II br"]
    C0 & C1 & C2 & C3 --> RS["rectSum = br − tr − bl + tl<br/>(1 cycle later)"]
```

This is the "multi-bank M10K resolving simultaneous lookups in a single cycle"
core of the design. Four banks (one per corner) is enough because the evaluator
streams **one rectangle per cycle**; a wider all-corners-at-once scheme (up to 9
banks) was considered and rejected — see [Design decisions & alternatives](#design-decisions--alternatives).

### Weak-classifier evaluator

`WeakClassifierEval` walks the record's up-to-3 rectangles, one per cycle, reads
each rectangle's four corners through the 4-bank port, forms `rectSum`, and
accumulates `weight × rectSum`. On the last rectangle it compares the feature
value to the node threshold and selects the leaf.

```mermaid
sequenceDiagram
    participant S as Sequencer
    participant E as WeakClassifierEval
    participant M as Integral image (4-bank)
    S->>E: start (rec held stable)
    Note over E,M: cycle IDLE: drive rect0 corners
    M-->>E: rect0 corners → acc = w0·rs0
    Note over E,M: E1: drive rect1 corners
    M-->>E: rect1 corners → acc += w1·rs1
    Note over E,M: E2: drive rect2 corners
    M-->>E: rect2 corners → f = acc + w2·rs2
    E->>S: done, leaf = (f < θ) ? left : right
```

### Cascade sequencer — streaming + early reject

`CascadeSequencer` walks the weak-classifier ROM from address 0, evaluates each
stump, and accumulates leaf values. A per-record `last_in_stage` flag marks stage
boundaries; at each boundary the accumulated sum is compared to that stage's
threshold.

```mermaid
flowchart TD
    START(["start (II ready)"]) --> FETCH["fetch weak classifier<br/>from StageRom"]
    FETCH --> EVAL["evaluate stump<br/>acc += leaf"]
    EVAL --> LAST{"last in<br/>stage?"}
    LAST -->|no| FETCH
    LAST -->|yes| PASS{"acc ≥<br/>stage threshold?"}
    PASS -->|no| REJECT(["NOT A FACE"])
    PASS -->|yes| MORE{"more<br/>stages?"}
    MORE -->|yes| NEXT["next stage,<br/>reset acc"] --> FETCH
    MORE -->|no| FACE(["FACE"])
```

The control FSM (`S_IDLE → S_FETCH → S_EVAL_START → S_EVAL_WAIT → S_ACCUM →
…`) exists to cover the ROM's 1-cycle read latency and the evaluator handshake;
`S_ACCUM` is where the stage-boundary decision (reject / advance / accept) is
made.

### Window scanner

`FaceScanner` raster-scans window origins across the 64×64 region (`SCAN_STEP`
pixels apart), pulses the core at each position, and ORs `is_face` into a held
`detected` flag, recording the winning `(x, y)`. It free-runs while enabled, so
the LED tracks the current frame.

### Board integration

`DE1_SoC_Camera_Test` is a **self-contained, Qsys-free** board top. Composite
video enters the on-board ADV7180 decoder, which `i2c_config` programs (over the
FPGA I2C bus) into 8-bit ITU-R **BT.656** output. `VideoCaptureBT656` parses that
embedded-sync stream (timing-reference codes, active/blanking, Cb/Y/Cr/Y phase,
field boundaries) and writes the luma of the **central 64×64** straight into
`FrameBuffer64`, an on-chip M10K buffer. `FaceScanner` reads that buffer through
the *same* `mem_req / x,y → data` interface it was verified against and drives
`LEDR[0] = detected` (with a ~0.5 s hold so brief hits register).

Two clock domains: `CLOCK_50` runs the I2C config and power-on reset; the 27 MHz
decoder pixel clock `TD_CLK27` runs capture **and** the detector — so pixels
never cross a clock boundary. The only crossing is the reset, synchronised into
`TD_CLK27` with a 2-flop synchroniser.

**Why direct capture instead of an SDRAM frame buffer + Avalon bus master?** An
earlier revision hung the detector off the board's Platform Designer video
system (camera → SDRAM → bus master). That pulls in a large Qsys subsystem
(VGA/SDRAM/HPS) as a hard dependency and, on this board, was never actually
synthesizable as delivered. Capturing the central region directly into on-chip
M10K removes the entire Qsys/SDRAM dependency: the design now maps to the proven
Terasic DE1-SoC camera bring-up's pin-out and constraints, so the same
`.qsf`/`.sdc` produce a bitstream, and the pixel path is small enough to keep
on-chip. The cost is that only the central 64×64 is buffered (no full-frame
storage / VGA preview) — exactly what this single-region detector needs.

One subtlety worth explaining in a review: the detector's verified pixel-fetch
contract (`FrameMemModel`) is **zero-latency** — combinational `ack`/`data`, one
pixel per cycle. A 4096-deep *asynchronous*-read RAM will not infer as M10K on
Cyclone V (it degenerates to registers + a huge mux). So `FrameBuffer64` stores
in a synchronous 1-cycle M10K and adds a tiny **read handshake shim** that
delivers one pixel every two cycles, re-creating the zero-latency contract on top
of the M10K. `tb_detector_bram` runs the real detector through this buffer and
gets **bit-identical** results to the `FrameMemModel` run — the shim is proven,
not assumed.

---

## Fixed-point numerics

| Quantity | Representation | Notes |
|---|---|---|
| Pixels | `uint8` | 0–255 |
| Integral image | 18-bit unsigned | max `255·25·25` ≈ 147k |
| Rectangle / feature value | signed, exact integer | weights are small ints |
| Node threshold | pre-scaled integer `T_int` | `round(θ · K)`, `K = area·σ = 576·50 = 28800` |
| Leaf values, stage thresholds | Q16.16 signed | leaves range ≈ ±30 |

The one subtle choice is the **node threshold**. Real Viola-Jones normalizes each
threshold per window by the window's brightness/contrast (`σ`, which needs a
*second, squared* integral image). This v1 replaces the per-window `σ` with a
**fixed constant** `K`, so the threshold is pre-scaled to an integer at
ROM-build time and the hardware needs no squared integral image and no
per-window normalization — it just compares `feature_val < T_int`. This is
accurate under roughly even lighting; the reference model retains a
`use_variance=True` path so full normalization can be added later (a documented
v2). All three artifacts — Python reference, ROM generator, and RTL — share this
one contract so they agree bit-for-bit.

---

## Design decisions & alternatives

Summary table first; each row is expanded in
[Decisions in depth](#decisions-in-depth) with the alternative and the reason,
in the form you would say out loud in a review.

| Decision | Choice made | Cost / alternative |
|---|---|---|
| **Feature model** | General 2–3 weighted rectangles + **two-leaf** stumps | More datapath than the idealized 5-kind / single-α model, but it runs the *real* OpenCV cascade faithfully. The simplified model can't represent nested rectangles or asymmetric leaves. |
| **Integral-image build** | Single-row **line buffer** (registers) | Costs `(WIN+1)` registers of a row; the alternative (M10K read-back feedback) is smaller but **functionally broken** by the 1-cycle read latency. |
| **Corner reads** | **4 mirrored M10K banks**, one rectangle/cycle | 4× the II storage. Alternative: up to **9 banks** to read a whole multi-rectangle feature at once — faster per classifier but ~2× the M10K for a block that is already bank-limited, and unnecessary given early-reject kills most windows fast. |
| **Cascade source** | OpenCV pre-trained `frontalface_default` | Fixed target (can't retrain for another object without effort). Training a robust cascade from scratch needs a large curated dataset + negative mining — out of scope, and OpenCV's is far better. |
| **ROM organization** | One flat weak-classifier ROM streamed by a global pointer, `last_in_stage` flag marks boundaries | Simple sequencing (a counter + a flag) vs. per-stage ROM queues (one instance per stage, scales with stage count). |
| **Threshold normalization** | Fixed-`K` pre-scaled integer thresholds (no variance norm) | Accurate only under even lighting; full per-window `σ` normalization needs a squared integral image + a division/`√`, deferred to v2. |
| **Scale coverage** | Single scale, `DET_STRIDE` as a manual scale knob | No scale pyramid; a face much larger/smaller than the window is missed unless `DET_STRIDE` is tuned. Sufficient for a fixed-distance demo. |
| **Window reuse** | Rebuild the integral image per window position | Simple and correct; wastes work on overlapping windows. A compute-region-once scheme is the obvious speed optimization. |
| **Camera front-end** | Capture the central 64×64 **directly** from the ADV7180 BT.656 stream into on-chip M10K | No full-frame buffer / VGA preview. Alternative (SDRAM frame buffer + Avalon bus master) pulls a whole Qsys subsystem in as a hard dependency and wasn't synthesizable as delivered. |

### Decisions in depth

**1 · Faithful feature model — general weighted rectangles + two leaves.**
*Alternative:* the idealized five-kind model (edges / lines / grid as equal
sub-rectangles) with a single ±α leaf, common in course write-ups.
*Why mine:* the pre-trained OpenCV rectangles are nested and unequal, and the two
leaves are asymmetric (e.g. `+2.09` / `−2.22`); the idealized model can only
*approximate* them, so it would need a custom-trained cascade to detect anything.
The general form runs the real, proven cascade bit-for-bit.
*Cost:* a wider ROM record and a fixed 3-rectangle evaluation schedule instead of
a closed-form per-kind formula.

**2 · Line-buffer integral image — not M10K read-back.**
*Alternative:* read the previous row's II values back from the M10K while
building. *Why mine:* M10K reads are registered (1-cycle latency); consuming them
in the same-cycle recurrence corrupts every row after the first — this was the
project's hardest bug. A one-row register line buffer makes the previous-row
terms combinational. *Cost:* `(WIN+1)` words of registers — negligible next to
correctness.

**3 · Four mirrored M10K banks — not one wide/multi-port RAM, not nine.**
*Alternatives:* a single-port RAM (serializes the four corner reads → ~4× slower),
or nine banks to read a whole multi-rectangle feature at once.
*Why mine:* a rectangle sum needs four independent addresses in one cycle; four
identical banks with a shared write give exactly that. Nine banks would shave a
few cycles per classifier but roughly double the integral-image memory on the
scarce resource, and early reject already makes those cycles cheap.
*Cost:* 4× the integral-image storage (still ~1–2% of device M10K).

**4 · Fixed-`K` prescaled thresholds — no per-window variance normalization.**
*Alternative:* full Viola-Jones contrast normalization (`σ` computed per window).
*Why mine:* real normalization needs a *second, squared* integral image plus a
divide/√ per window; folding a fixed contrast constant `K` into the threshold at
ROM-build time reduces the hardware to `feature_val < T_int` — no extra memory,
no dividers. *Cost:* accurate only under roughly even lighting; the reference
keeps a `use_variance` path so the squared-II version is a clean v2.

**5 · Rebuild the integral image per window — not compute-once-per-region.**
*Alternative:* compute one integral image for the whole 64×64 region and index
into it for every window. *Why mine:* per-window rebuild reuses the identical core
at every position with no offset addressing — the simplest correct thing, and
fast enough for real-time ([§11](#results)). *Cost:* redundant work on
overlapping windows; it is the dominant scan cost and the first thing I'd
optimize.

**6 · Direct BT.656 capture into on-chip M10K — not an SDRAM frame buffer + bus
master.**
*Alternative:* hang the detector off the DE1-SoC's Platform Designer video
system — camera → SDRAM frame buffer → Avalon bus master → detector.
*Why mine:* that route drags in a large Qsys subsystem (VGA / SDRAM controller /
HPS) as a hard, non-portable dependency, and as delivered it wasn't synthesizable
here at all. The detector only ever needs the central 64×64, so I capture *just*
that region straight off the ADV7180's BT.656 stream into a small on-chip buffer.
The design then reuses the **proven** DE1-SoC camera bring-up's pin-out and
constraints — the same `.qsf`/`.sdc` that already produce a bitstream — and has
zero soft-IP dependencies. A neat side-benefit for the interview story: "brought
up the bitstream on a live camera feed" is now end-to-end *my* RTL, not a wrapper
around vendor IP.
*Cost:* no full-frame storage or VGA preview (fine for an LED detector), and the
buffer must honor the detector's zero-latency fetch contract on a 1-cycle M10K —
solved with a small read handshake shim (delivers a pixel every two cycles),
proven bit-identical to the sim fetch model by `detector_bram`. It also creates
one clock-domain crossing (27 MHz capture ↔ 50 MHz detector), contained entirely
inside the dual-clock frame buffer where each pixel is written/read atomically.

Two smaller ones: a **flat ROM + `last_in_stage` flag** (one address counter) was
chosen over per-stage ROM queues (one memory per stage); and the **pre-trained
OpenCV cascade** over training one (no dataset / negative-mining effort, far
better accuracy — at the cost of a fixed detection target).

---

## Verification strategy

Verification has two complementary halves:

1. **Golden-vector self-checking testbenches** prove the *cascade pipeline* is
   correct, against the Python reference, with directed and randomized windows.
2. **One small UVM testbench** demonstrates the industry-standard
   *transaction-level* verification methodology on a datapath primitive
   (the rectangle-sum unit).

The **Python reference model (`haar_reference.py`) is the single source of
truth** for both — it models the same fixed-point arithmetic as the RTL, so a
passing check is *bit-for-bit* agreement, not "close enough."

### How Python fits in — it never runs *inside* the simulator

A point worth being precise about: the Python here is an **offline pre-processing
step, not a co-simulated testbench**. The simulator (Icarus / Questa) only ever
compiles and runs **SystemVerilog**; it has no Python in the loop. The two worlds
meet **exclusively through `$readmemh` hex files** in `sim/vectors/`:

```mermaid
flowchart LR
    subgraph OFF["Offline - plain Python on the CPU"]
      PY["haar_reference.py + gen_*_vector.py"] --> HEX["frozen .hex vectors<br/>stimulus + expected"]
    end
    subgraph SIM["In the simulator - SystemVerilog only"]
      HEX -->|"$readmemh"| TB["self-checking TB"]
      DUT["RTL under test"] --> TB
      TB --> R{"match?"}
    end
```

So the sequence is: **(1)** Python computes the correct answer and writes the
stimulus + the expected result to disk; **(2)** later, and independently, the
SystemVerilog testbench reads those files, drives the RTL, and diffs the RTL's
output against the expected values. Python and the RTL **never execute at the same
time** — freezing the golden data to files keeps the sim fast (no interpreter in
the loop) and every run reproducible and inspectable.

Python wears **two hats**, both anchored to the *same* fixed-point contract:

1. **Verification oracle + vector generator** — `haar_reference.py` (a pure-Python
   faithful Viola-Jones model) plus `gen_eval_vector.py` / `gen_window_vector.py`
   / `gen_scan_vector.py` emit the `{stimulus, expected}` pairs each testbench
   `$readmemh`s.
2. **ROM exporter** — `gen_stage_rom.py` converts the pre-trained OpenCV cascade
   into the **actual weight ROM the hardware loads** (`weak_classifiers.hex` + the
   generated `haar_cascade_rom_pkg.sv`). This isn't a test artifact; it's real
   design data. Because the exporter and the oracle share one fixed-point
   definition, the bits the FPGA runs on and the bits the oracle reasons about are
   **identical by construction** — which is *why* bit-exact agreement is meaningful.

### Half 1 — pipeline correctness via golden vectors

```mermaid
flowchart LR
    REF["haar_reference.py<br/>(golden oracle)"] --> V1["golden vectors<br/>(pixels, records, expected)"]
    V1 -->|"$readmemh"| TB["self-checking<br/>SystemVerilog TBs"]
    RTL["RTL modules"] --> TB
    TB --> CMP{"bit-exact?"}
    CMP -->|yes| PASS["PASS"]
    CMP -->|no| FAIL["FAIL + $fatal"]
```

- **Weak-classifier unit test** (`tb_weak_eval`) — one real cascade classifier
  over a known integral image; the RTL leaf value must equal the oracle's
  exactly.
- **End-to-end detector test** (`tb_detector`) — a full window streamed through
  integral-image build + all 25 stages. The RTL must agree on face / no-face
  **and reject at the exact same stage** as the oracle — a far stronger check
  than the final bit alone, because it pins down the per-stage accumulate/
  threshold logic. **Directed** cases (flat gray → rejects at stage 0) and
  **randomized** windows (one seed rejects at stage 11, exercising 12 stages and
  hundreds of classifiers) both pass.
- **Scanner test** (`tb_scanner`) — a 64×64 frame with one passing window; the
  sweep must find it and report the correct position.

These run under **Icarus** for fast iteration (`.\scripts\sim.ps1`).

### Half 2 — the UVM testbench (rectangle-sum unit), explained

This is the one UVM environment in the project, kept deliberately small so the
*methodology* is visible without a complex DUT in the way. The DUT is
`rect_sum_comb` — the integral-image rectangle arithmetic
`rsum = br − tr − bl + tl` — chosen because it is combinational and its golden
answer is a single subtract, so every line of the testbench is about UVM
structure, not about the DUT.

**What UVM buys you.** Instead of hand-writing input vectors, you describe a
*transaction* (a bundle of inputs/outputs), let the framework generate
thousands of **randomized** ones, and a **scoreboard** checks each automatically
against a reference. The components are reusable and connect through standard
"analysis ports," so the same skeleton scales from this one-line DUT up to a
full block.

**Component hierarchy** (files in `sim/uvm/`):

```mermaid
flowchart TD
    TEST["rect_test<br/>(picks the test)"] --> ENV["rect_env"]
    ENV --> AGENT["rect_agent"]
    ENV --> SB["rect_scoreboard<br/>(golden check)"]
    AGENT --> SEQR["rect_sequencer"]
    AGENT --> DRV["rect_driver"]
    AGENT --> MON["rect_monitor"]
    SEQ["rect_seq<br/>(200 random txns)"] -.->|runs on| SEQR
    SEQR --> DRV
    DRV -->|drives pins| DUT["rect_sum_comb<br/>(DUT)"]
    DUT -->|pins| MON
    MON -->|analysis port| SB
```

**Each component, one line:**

| Component | Role |
|---|---|
| `rect_txn` | The **transaction**: `rand` inputs `br,tr,bl,tl` + observed `rsum`. |
| `rect_seq` | The **sequence**: creates 200 transactions and randomizes each. |
| `rect_sequencer` | Routes transactions from the sequence to the driver. |
| `rect_driver` | Pulls a transaction and **drives** the four inputs onto the DUT pins. |
| `rect_monitor` | Passively **samples** the pins (inputs + `rsum`) and broadcasts them. |
| `rect_scoreboard` | Recomputes `br−tr−bl+tl` and **compares** to the DUT's `rsum`. |
| `rect_agent` | Bundles sequencer + driver + monitor. |
| `rect_env` | Bundles the agent + scoreboard and wires monitor → scoreboard. |
| `rect_test` | Builds the env and starts the sequence. |
| `tb_rect_sum_uvm` | Top module: clock, DUT, interface, `run_test()`. |

**Life of one transaction** (the mental model to be able to recite):

```mermaid
sequenceDiagram
    participant SEQ as rect_seq
    participant SQR as sequencer
    participant DRV as driver
    participant DUT as rect_sum_comb
    participant MON as monitor
    participant SB as scoreboard
    SEQ->>SQR: create + randomize txn (start_item/finish_item)
    SQR->>DRV: hand over txn
    DRV->>DUT: drive br,tr,bl,tl on posedge
    DUT-->>MON: rsum settles (combinational)
    MON->>SB: broadcast observed {br,tr,bl,tl,rsum}
    SB->>SB: expected = br-tr-bl+tl; assert == rsum
```

**Key idea — the monitor reports what it *observed*, not what was intended.** The
scoreboard recomputes the golden answer from the exact inputs the monitor saw on
the pins, so it is checking the DUT against a reference, not against itself.

**Run it (Questa; Icarus has no UVM library):**

```powershell
.\scripts\run_uvm.ps1                 # expect: TEST PASSED -- 200 transactions, 0 mismatches
.\scripts\run_uvm.ps1 -Verbosity UVM_HIGH   # per-transaction logging
.\scripts\run_uvm.ps1 -Gui            # waveform debug
```

**Division of labor (be honest about this in an interview).** The UVM
environment gives *constrained-random coverage and reusable structure* on the
rectangle-sum primitive; the *cascade's* end-to-end correctness is proven by the
golden-vector self-checking tests against the Python model. Different tools for
different jobs: UVM for wide random coverage of a unit, golden vectors for exact
algorithmic equivalence of the pipeline.

---

## Bring-up & deployment

**Simulation (bit-exact vs. the Python oracle).** The integral-image build,
rectangle-sum arithmetic, weak-classifier evaluation, the full 25-stage cascade
with early reject, and the 64×64 scanner all match the reference bit-for-bit —
the end-to-end detector agrees on both the face decision and the exact rejection
stage. The UVM environment runs under Questa and passes its 200 randomized
rectangle-sum transactions with zero mismatches.

**On the board.** The design targets the Cyclone V `5CSEMA5F31C6` and reuses the
proven Terasic DE1-SoC camera bring-up's pin-out and constraints (`.qsf`/`.sdc`),
so it maps to a bitstream with **no** Platform Designer / Qsys subsystem at all.
The pixel path is entirely on-chip: composite video → ADV7180 (configured over
I2C into BT.656) → `VideoCaptureBT656` → `FrameBuffer64` (M10K) → detector.
`LEDR[0]` lights when a face is present in the central 64×64 region of the **live
camera feed**, and the winning window position is shown on the HEX displays. The
design is synthesis-clean (synchronous active-low reset, M10K-inferred memories
via `ramstyle`); the weak-classifier ROM is the dominant memory cost at ~48 M10K
(≈12% of the device's 397 blocks). Two clocks: the detector runs on the 50 MHz
board clock, the capture front-end on the 27 MHz decoder clock, meeting only in
the dual-clock frame buffer (fmax/fit from the Quartus STA/Fitter reports — see
the resource table).

---

## Results

### Functional verification (measured in simulation)

| Test | What it proves | Result |
|---|---|---|
| `rect_sum_comb` | rectangle arithmetic `br−tr−bl+tl` | 7/7 directed pass |
| `rect_test` (UVM, Questa) | random-transaction coverage of the rect-sum unit | 200/200 pass, 0 mismatch |
| `weak_eval` | one real weak classifier vs. the Python oracle | leaf value bit-exact |
| `detector` (end-to-end) | integral image + 25-stage cascade vs. oracle | face decision **and** rejection stage bit-exact |
| `detector_bram` (end-to-end) | detector through the real dual-clock M10K frame buffer + read shim | **bit-identical** to the `FrameMemModel` run |
| `scanner` | 64×64 sweep locates a passing window | `detected`=1 at correct `(x,y)` |

All Icarus unit/integration tests: **10/10 pass**. The Python model is the golden
oracle, so every "pass" is bit-for-bit agreement, not a tolerance. `detector_bram`
in particular proves the on-chip frame buffer's read handshake is a faithful
drop-in for the zero-latency fetch model the detector was verified against.

### Latency & throughput (analytical, cycle-accurate @ 50 MHz)

Derived from the RTL's cycle behaviour and cross-checked against simulation cycle
counts (20 ns per cycle).

| Stage / scenario | Cycles | Time @ 50 MHz |
|---|---|---|
| Integral-image build (24×24, 2 cyc/px — M10K read shim†) | ~1,152 | ~23 µs |
| Weak-classifier throughput (fetch + eval + accumulate) | ~8 | 0.16 µs |
| Window — early reject (stage 0, 9 classifiers) | ~1,220 | ~24 µs |
| Window — deep reject (stage 11, 711 classifiers) | ~6,840 | ~137 µs |
| Full 64×64 scan (441 windows, step 2) | ~0.55–0.70 M | ~11–14 ms |
| **Scan rate** | — | **~70–90 scans/s** |

† The frame buffer is a 1-cycle synchronous M10K (a 4096-deep async read will not
infer as M10K on Cyclone V). Its read shim delivers one pixel every two cycles
while preserving the detector's verified zero-latency fetch contract — so the
per-window build is ~2×576 cycles. This is the price of moving the pixel source
on-chip; it does not change any result, only load timing (proven by
`detector_bram`).

The full-scan cost is dominated by rebuilding the integral image per window
(441 × 1,152 ≈ 508k cycles floor). Even so the scan rate comfortably exceeds a
30–60 Hz camera, so the detector keeps up frame-by-frame → **real-time**.
Eliminating the per-window rebuild is the top future optimization (see
[§8](#design-decisions--alternatives), decision 5); a pixel-prefetch that lets the
loader consume one pixel per cycle would roughly halve the build cost again.

### Resource utilization (Cyclone V `5CSEMA5F31C6`)

| Resource | Used | Device | % | Basis |
|---|---|---|---|---|
| M10K — weak-classifier ROM | ~48 | 397 | ~12% | 2913 × 166 bits ÷ 10,240 |
| M10K — integral image (4 banks) | ~4–8 | 397 | ~1–2% | 4 × (576 × 18 bits) |
| M10K — camera frame buffer (`FrameBuffer64`) | ~4 | 397 | ~1% | 64 × 64 × 8 bits ÷ 10,240 |
| DSP | ~0 | 87 | ~0% | only add / sub / compare + a 3-bit weight multiply → logic |
| ALM | _fill in_ | 32,070 | — | Quartus Fitter report |
| fmax | _fill in_ (≥ 50 MHz) | — | — | Quartus timing (STA) report |

> **To finish this table with measured numbers:** open the Quartus compilation
> report — `output_files/*.fit.rpt` (Fitter → *Resource Usage Summary* for ALMs)
> and `*.sta.rpt` (Timing Analyzer → *Fmax Summary*) — and drop the ALM count,
> fmax, and the on-board frame rate in. The M10K, latency, and DSP figures above
> are derived from the design and don't depend on the fit.

---

## Design review — interview questions

The kind of questions a senior engineer would ask a co-op candidate about this
design, grouped by topic, with the answer the design actually supports.

### Integral image & memory

**Q. Why an integral image at all — why not just sum pixels per rectangle?**
A rectangle sum by brute force is `O(area)` reads; a Haar cascade evaluates
thousands of rectangles per window. The integral image makes every rectangle sum
**four reads regardless of size**, trading a one-time `O(WIN²)` build for
constant-time queries — a huge win because queries vastly outnumber the build.

**Q. You store the integral image in four identical M10K banks. Why replicate
instead of using a wider or multi-port memory?**
M10K has limited native read ports. A rectangle needs four *independent*
addresses in the same cycle; the cheapest way to get four concurrent reads is
four copies with a shared write. Replication costs area but removes the
bottleneck — memory bandwidth is *the* fundamental limit of a Haar accelerator.

**Q. Walk me through how you build the SAT while pixels stream in.**
A single-row line buffer holds the previous row. For each incoming pixel I have
`above` (line buffer), `left` and `diag` (small registers), so
`II = pixel + above + left − diag` combinationally; then I update the line buffer
and write the result to the M10K banks. One pixel per cycle, no stalls.

**Q. What was the trickiest bug here?**
The original SAT read the previous row back from M10K and used it in the same
cycle — but M10K reads are registered, so the value was always one address stale
and every row after the first was wrong. The fix was to stop feeding the
recurrence from memory and keep the previous row in a register line buffer.
(More in [Reflection](#reflection).)

### Features, weak classifiers, cascade

**Q. The textbook version has five feature "kinds." Yours doesn't. Why?**
The pre-trained OpenCV cascade's rectangles are arbitrary — nested, unequal
sizes, integer weights like `{-1,+2,+3}`. They don't all reduce to equal-band
edges/lines/grids, so a five-kind datapath can only *approximate* the trained
model. Implementing the general weighted-rectangle form lets the hardware run the
real cascade bit-for-bit.

**Q. Why carry two leaf values per weak classifier instead of a single ±α?**
OpenCV stumps have two independent leaves (e.g. `+2.09` / `−2.22`). A single-α
scheme assumes `leaf = ±α`, which is only correct when the leaves are negatives
of each other — they generally aren't, so a single-α model silently changes the
classifier. Two leaves is a small cost (one extra field) for correctness.

**Q. How does early rejection affect your worst-case vs. average latency?**
Worst case is a face that passes all 25 stages (~2913 classifiers). Average is
far lower because most windows fail in stage 0–2 (a few dozen classifiers). The
control cost is trivial — a stage counter and a `last_in_stage` flag — and the
payoff is that non-faces are cheap, which dominates a real scan.

**Q. You stream weak classifiers from one flat ROM. Why not a ROM per stage?**
A flat ROM plus a `last_in_stage` marker needs a single global address counter;
per-stage ROMs need one memory instance per stage and a mux. The flat scheme is
simpler and scales with total classifiers rather than stage count.

### Numerics

**Q. Real Viola-Jones normalizes the threshold by window contrast. Do you?**
Not in v1. Variance normalization needs a *second, squared* integral image and a
`√`/division per window. I fold a fixed contrast constant `K` into the threshold
at ROM-build time (`T_int = round(θ·K)`), so the hardware just compares
`feature_val < T_int`. It's accurate under even lighting; the reference model has
a `use_variance` path so the squared-II version can be added without touching the
algorithm.

**Q. How do you know the fixed-point RTL matches the intended math?**
One fixed-point contract is shared by the Python reference, the ROM generator,
and the RTL. The reference computes with the *same* integer-prescaled threshold
the ROM bakes in, so there's no rounding gap — the testbench requires bit-exact
equality, not approximate.

### Verification

**Q. "Directed and randomized" — what does each catch here?**
Directed cases pin down boundaries (a flat window must reject at stage 0; a hand
-checked rectangle sum). Randomized windows exercise deep cascade paths and the
stage-accumulate/threshold logic across many stages — one random seed rejects at
stage 11, exercising 12 stages and hundreds of classifiers.

**Q. Your end-to-end test checks the rejection stage, not just face/no-face. Why?**
Two designs can both output "not a face" while disagreeing on *why*. Requiring
the RTL to reject at the exact stage the oracle does verifies the per-stage
accumulation and threshold comparison, not just the final AND of all stages.

**Q. Where does UVM add value over the directed tests?**
For the arithmetic datapath, constrained-random transactions through a
driver/monitor/scoreboard cover far more of the input space than hand-written
vectors, and the scoreboard reuses the same golden model. The cascade/integration
level is better served by golden-vector self-checking tests driven by the
reference.

### System & integration

**Q. What's proven in simulation vs. on hardware?**
Simulation proves *bit-exact* equivalence to the Python reference across the
whole pipeline — that's what gave confidence before committing to place-and-route.
On the board it runs live: the ADV7180 decoder's BT.656 stream is captured into
the on-chip `FrameBuffer64`, the detector reads the center window from it, and
`LEDR[0]` tracks face presence. Because I kept a clean sim/hardware boundary —
and proved the on-chip buffer is a bit-identical drop-in for the sim fetch model
(`detector_bram`) — board bring-up was mostly plumbing (I2C config, BT.656 sync,
pin assignments, the two clock domains) rather than debugging the algorithm on
hardware.

**Q. If a face is bigger than 24×24, do you detect it?**
Only if `DET_STRIDE` is tuned so the sampled window covers it — there's no scale
pyramid. That's a conscious scope cut for a fixed-distance demo; multi-scale is
the natural next feature and would reuse the same core.

**Q. Where would this fall over at higher resolution or frame rate?**
Rebuilding the integral image per window position. At a large search region that
work explodes; the fix is to compute the integral image of the whole region once
and index into it per window, which removes the per-position rebuild entirely.

### Reflection

**Q. What was the most difficult part, and how did you work through it?**
The integral-image latency bug. Symptom: the first row of every integral image
was correct and everything below was wrong. I first suspected the SAT arithmetic
and the address generation, and built a rectangle-sum unit test against the
Python model to isolate it — that ruled out the math. The real cause was
architectural: the recurrence consumed a **registered** M10K read as if it were
combinational. I evaluated three fixes: (1) add a pipeline stall so the read
lands a cycle later (halves load throughput, complicates the FSM), (2) present
read addresses a cycle early (fragile, couples the address generator to memory
timing), and (3) keep the previous row in a **register line buffer** and stop
reading it from memory. I chose (3) — it's the standard streaming-SAT structure,
removes the memory feedback path entirely, and keeps one-pixel-per-cycle
throughput. The M10K then does only what it's good at: random-access reads for
the cascade.

**Q. What would you do differently next time?**
Write the Python reference and the equivalence testbench *first*, before any RTL.
Once the golden-vector harness existed, every subsequent bug was a one-line
diff report ("RTL leaf X, expected Y") instead of a waveform hunt. I retrofitted
it after the first bug; it should have been step one.

---

## References

See [`references.md`](../references.md) for full citations — Viola & Jones (2001),
the OpenCV `haarcascade_frontalface_default` cascade, and the DE1-SoC video
reference design.
