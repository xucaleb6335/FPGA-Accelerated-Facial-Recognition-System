# Portfolio — FPGA-Accelerated Face Detection (DE1-SoC)

A scaffold for the portfolio writeup. Sections are pre-filled from the real
development history; fill the **[ADD]** placeholders with screenshots, the board
photo/video, and your measured Quartus numbers. The deep technical writeup already
exists in [DESIGN.md](DESIGN.md) — this file is the *narrative* that links to it.

---

## 1. One-liner
A real-time Viola-Jones **Haar-cascade face detector in SystemVerilog** on the
Terasic DE1-SoC (Cyclone V). Live composite video in → **`LEDR[0]` lights when a
face appears in the central 64×64 region** of the frame. Verified bit-for-bit
against a Python reference model, then brought up on hardware from a live camera.

## 2. Résumé bullets this substantiates
> - Designed a real-time Viola-Jones Haar cascade face detector in SystemVerilog
>   on the DE1-SoC, including the integral-image generator, weak-classifier and
>   cascade-stage logic, and a multi-bank M10K memory layout resolving
>   simultaneous lookups in a single cycle.
> - Verified the pipeline with a UVM-based testbench and against a Python
>   reference model using directed and randomized testcases, then brought up the
>   bitstream and validated detection on a live camera feed.

## 3. Headline results
- **10/10** simulation tests pass, **bit-exact** vs. the Python oracle (face
  decision *and* the exact cascade rejection stage).
- Detector runs on the 50 MHz board clock; capture on the 27 MHz pixel clock.
- Real-time: ~70–90 full 64×64 scans/s (analysis in [DESIGN.md §11](DESIGN.md#results)).
- Resource cost dominated by the weak-classifier ROM (~48 M10K, ~12% of device).
- **[ADD]** measured ALM count + fmax from your Quartus Fitter/STA reports.
- **[ADD]** short clip / photo of the board with `LEDR[0]` lit on a face.

---

## 4. Architecture (link, don't repeat)
Full diagrams and microarchitecture are in **[DESIGN.md](DESIGN.md)**. The
30-second version:

```
ADV7180 decoder ──BT.656──► VideoCaptureBT656 ──► FrameBuffer64 (M10K)
                            (crop central 64×64)         │
                                                 FaceScanner (24×24 sliding window)
                                                         │
                                          IntegralImage → CascadeSequencer → is_face
                                                         │
                                                     LEDR[0]
```
- **[ADD]** Quartus **RTL Viewer** screenshot (Tools → Netlist Viewers) — shows
  the FSMs, the 4 mirrored M10K banks, and the datapath as a schematic.

---

## 5. Development story — iterations, dead-ends, and fixes
This is the most interesting part of a portfolio: *what I tried, why it was wrong,
and what I learned.* Each of these is a real turning point in the git history
(Feb–Jul 2026).

| # | I first tried… | Why it was wrong | What I did instead | Lesson |
|---|---|---|---|---|
| 1 | Full **CNN + Haar + OOD** pipeline (3-phase plan) | Too much surface area for one person to get *working* on hardware | Scoped hard to **Haar-only → LED** | Ship a working slice before a grand design |
| 2 | Idealized **"5-kind" Haar feature** model, single leaf | Can't represent the *real* OpenCV cascade (nested/unequal rects, two asymmetric leaves) | Rewrote to **general weighted rectangles + two-leaf stumps** | Match the data format of your real input, not a textbook simplification |
| 3 | Integral image reading the previous row **back from M10K** | M10K reads are **registered (1-cycle latency)** → corrupts every row after the first | **Register line buffer** makes previous-row terms combinational | Know your memory's timing before you build a recurrence on it |
| 4 | Detector hung off the board's **Qsys/SDRAM** video system + Avalon bus master | Pulls in a huge Platform Designer subsystem as a hard dependency; **not synthesizable as delivered** | **Direct BT.656 capture** of the central 64×64 into on-chip M10K | Remove dependencies you don't control; capture only what you need |
| 5 | Plain **combinational-read** frame buffer (to match the sim model) | A 4096-deep async read **won't infer as M10K** on Cyclone V (degenerates to registers + mux) | Synchronous M10K + a **2-cycle read handshake shim**, proven bit-identical | Respect the target's memory primitives; wrap the constraint, don't fight it |

### Expanded writeups (pick 2–3 for the portfolio)
- **The integral-image latency bug (#3)** — the hardest bug. Symptom, how I found
  it (waveform of row 2 diverging), the fix, and the one-line comment I left so
  nobody rebuilds it. *This is the strongest "debugging" story.* Grab a
  `wave.ps1 detector` screenshot of the integral-image load for it.
- **Qsys → direct capture (#4)** — the biggest architectural pivot, and the one
  that made the design *actually build*. It also strengthened the résumé bullet:
  the whole pixel path is now my own RTL, not a wrapper around vendor IP.
- **Async → M10K + shim (#5)** — a clean "hardware constraint drove the design"
  story, and I *proved* the shim didn't change behavior with a dedicated
  testbench (`detector_bram`) rather than assuming it.
- **[ADD]** your own notes: what took longer than expected, what you'd time-box
  differently next time.

---

## 6. Key design decisions (with the alternatives)
Full "why I chose this over that" table is in
[DESIGN.md §8](DESIGN.md#design-decisions--alternatives). The headline ones a
reviewer will ask about:
- Faithful feature model vs. the simplified one (see #2 above).
- Line-buffer integral image vs. M10K read-back (see #3).
- **Four mirrored M10K banks** to read a rectangle's 4 corners in **one cycle**.
- Fixed-`K` prescaled thresholds vs. per-window variance normalization (v2).
- Direct capture vs. SDRAM frame buffer (see #4).

## 7. Verification approach
- **Python model is the single source of truth** — it mirrors the RTL's exact
  fixed-point arithmetic, so equivalence is *bit-exact*, not a tolerance.
- `$readmemh` **golden-vector exchange**: Python emits inputs + expected outputs,
  RTL testbenches self-check against them.
- **One UVM testbench** (rectangle-sum primitive) to demonstrate the
  industry-standard transaction/driver/monitor/scoreboard methodology.
- **[ADD]** a waveform screenshot from `wave.ps1` showing a checked transaction.

## 8. What I'd do next (shows you know the limits)
- **v2 lighting robustness:** per-window variance normalization (squared integral
  image) — the reference model already has the `use_variance` path.
- **Multi-scale:** an image pyramid instead of the single `DET_STRIDE` scale knob.
- **Throughput:** compute the region integral image once instead of per-window;
  a pixel prefetch to get the load back to 1 pixel/cycle.

## 9. Skills demonstrated (for the résumé / LinkedIn blurb)
SystemVerilog RTL · FSM & datapath design · on-chip memory (M10K) inference &
banking · clock-domain crossing · fixed-point arithmetic · Viola-Jones / classical
CV · Python golden-model verification · UVM · Icarus/Questa simulation · Quartus
synthesis & DE1-SoC bring-up · ITU-R BT.656 video / I2C sensor config.

## 10. Reproduce it
See [BUILD_AND_SIM.md](BUILD_AND_SIM.md): `.\scripts\sim.ps1` (fast, bit-exact
checks), `.\scripts\wave.ps1 <tb>` (waveforms), and the Quartus recipe for the
bitstream.

---

### Suggested portfolio artifacts to capture
- [ ] Board photo/video: `LEDR[0]` on a face vs. off a blank scene.
- [ ] Quartus **RTL Viewer** schematic (the 4 M10K banks read nicely).
- [ ] `wave.ps1` screenshots: integral-image load handshake; a cascade
      early-reject at a stage boundary.
- [ ] The **git graph** (Feb–Jul 2026) — shows steady, structured progress.
- [ ] Fitter/STA summary (ALM %, M10K %, fmax) once compiled.
- [ ] A 1-page version of the "iterations" table above — recruiters love it.
