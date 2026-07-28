# FPGA-Accelerated Face Detection

A real-time Viola–Jones face detector implemented entirely in SystemVerilog and running on a
Terasic DE1-SoC. Live composite video is decoded, displayed on a VGA monitor, and analysed by a
25-stage Haar cascade — with no CPU, no operating system, and no soft processor anywhere in the
design. Every pixel path is hardware.

| | |
|---|---|
| **Board** | Terasic DE1-SoC — Intel Cyclone V `5CSEMA5F31C6` |
| **Language** | SystemVerilog-2012 |
| **Toolchain** | Quartus Prime 24.1 Lite · Questa Intel FPGA Starter · Icarus Verilog 12 |
| **Video in** | Analog composite → ADV7180 decoder → ITU-R BT.656 |
| **Video out** | VGA 640×480 @ 60 Hz (ADV7123 DAC) |
| **Classifier** | OpenCV `haarcascade_frontalface_default` — 25 stages, 2,913 weak classifiers |

---

## Demo

<!--
  DEMO VIDEO GOES HERE.

  Easiest method (renders as an inline player, no repo bloat):
    1. Go to this repo on github.com -> Issues -> New issue
    2. Drag your .mp4 into the comment box and wait for it to finish uploading
    3. GitHub inserts a URL like:
         https://github.com/user-attachments/assets/xxxxxxxx-xxxx-xxxx
    4. Copy that URL, paste it on its own line below (bare URL, no markdown wrapper)
    5. Close the issue without submitting — the upload persists

  Alternative (GIF, always animates in the README but larger file):
    Save a short GIF to media/demo.gif and use:
      ![Live face detection demo](media/demo.gif)
-->

> **[ paste demo video URL here ]**

The detector sweeps the central region of the live camera feed. The overlay box turns **green** when
a face is detected and stays **red** otherwise; `LEDR[0]` mirrors the same signal on the board.

---

## How it works

```mermaid
flowchart TD
    CAM["Analog camera<br/>(composite video)"] --> ADV["ADV7180 decoder<br/>configured over I2C"]
    ADV -->|"BT.656, 8-bit @ 27 MHz"| PARSE["itu656_brightness<br/>sync detect + luma extract"]

    PARSE -->|"pixel stream<br/>(luma, row, col)"| FB["frame_buffer<br/>640x240x8 dual-clock M10K"]
    FB -->|"read @ 25 MHz"| VGACTRL["vga_controller<br/>640x480 @ 60 Hz timing"]
    VGACTRL --> DAC["ADV7123 DAC<br/>VGA monitor"]

    PARSE -->|"central region,<br/>decimated 4:1 / 2:1"| DET64["FrameBuffer64<br/>64x64x8 M10K"]
    DET64 --> SCAN["FaceScanner<br/>sliding 24x24 window, 2 scales"]
    SCAN --> CORE["HaarDetectorCore"]
    CORE --> II["IntegralImage<br/>line-buffer SAT"]
    CORE --> CASC["CascadeSequencer<br/>25 stages, early reject"]
    CASC --> ROM["StageRom<br/>2913 x 166-bit M10K"]
    CASC -->|"detected"| OVL["Box overlay<br/>green / red"]
    OVL --> DAC
```

**Integral image.** Each candidate window is loaded into a summed-area table so that the sum of any
rectangle can be computed with four lookups, independent of rectangle size. This is what makes
Haar features cheap enough to evaluate thousands of times per frame.

**Weak classifiers.** Every classifier reads two or three weighted rectangles, compares the result
against a trained threshold, and emits one of two leaf values. The arithmetic is integer add/subtract
and compare — no multipliers in the feature path.

**Cascade with early rejection.** The 25 stages run in order, accumulating leaf values. If a stage's
accumulator falls below its trained threshold the window is rejected immediately and the remaining
stages are skipped. Most background windows die in the first few stages, which is what makes the
detector fast; a window is only declared a face if it survives all 25.

**Fixed-point contract.** Thresholds are pre-scaled to integers (`K = 576 × 50 = 28800`) and leaf
values are Q16.16. The same contract is enforced in the Python model, the exported ROM, and the RTL,
which is what allows bit-exact comparison between software and hardware.

---

## Verification

The design is verified against a **Python reference model, offline** — Python never co-simulates
with the RTL. The two meet only through `$readmemh` files:

```
software/python/reference/haar_reference.py     faithful Viola-Jones oracle
              │  gen_*_vector.py
              ▼
      sim/vectors/*.hex        { stimulus, expected }   ← frozen, inspectable
              │  $readmemh
              ▼
      SystemVerilog testbench  drives RTL, diffs output
```

Python wears two hats: it is the **verification oracle** that produces golden vectors, and it is the
**ROM exporter** (`gen_stage_rom.py`) that turns the OpenCV XML into the weight ROM the hardware
actually loads. Because both sides share one fixed-point definition, agreement is meaningful rather
than coincidental.

| Testbench | What it proves |
|---|---|
| `tb_weak_eval` | One weak classifier is bit-exact vs the oracle |
| `tb_intg_img` | Integral image matches the reference SAT |
| `tb_detector` | Full 25-stage cascade, bit-exact and stage-exact |
| `tb_detector_bram` | Detector through the real M10K buffer is bit-identical to the ideal-memory run |
| `tb_scanner` | Sliding-window sweep finds the face at the expected position |

```bash
./scripts/sim.ps1              # run every testbench (Icarus, seconds)
./scripts/sim.ps1 detector     # run one
./scripts/wave.ps1 detector    # open waveforms in Questa
```

---

## Repository layout

```
hardware/
  haar/detector/      HaarDetectorCore, CascadeSequencer, WeakClassifierEval, StageRom, FaceScanner
  haar/integral_image/ IntegralImage + M10K storage and FSM
  system/             video front-end: itu656_brightness, frame_buffer, vga_controller,
                      vga_pll, i2c_config, FrameBuffer64
quartus/              DE1_SoC_Camera_Test.sv (board top), .qsf pin assignments, .sdc constraints
sim/unit/             self-checking SystemVerilog testbenches
sim/vectors/          generated golden vectors + weak_classifiers.hex (the weight ROM)
software/python/      cascade parser, ROM exporter, reference model, vector generators
scripts/              sim.ps1 (Icarus), wave.ps1 / qsim.ps1 (Questa), run_uvm.ps1
```

---

## Building

**Simulation** needs only Icarus Verilog — no Quartus, no licence, runs in seconds. Use this loop for
all RTL iteration.

**Synthesis** (Quartus Prime Lite, device `5CSEMA5F31C6`):

1. Open `quartus/DE1_SoC_Top.qpf`, top-level entity `DE1_SoC_Camera_Test`.
2. Source files (the detector subtree is pulled in through `` `include ``, so only these are added):
   `vga_pll.sv`, `vga_controller.sv`, `frame_buffer.sv`, `itu656_brightness.sv`, `seg7.sv`,
   `i2c_config.sv`, `FrameBuffer64.sv`, `FaceScanner.sv`, `DE1_SoC_Camera_Test.sv`
3. Set the Verilog macro so the weight ROM initialises:
   `WC_INIT_HEX="../sim/vectors/weak_classifiers.hex"`
4. `DE1_SoC_Camera_Test.sdc` must be in the project — without timing constraints the design will not
   fit reliably.
5. Compile, then program `output_files/*.sof` over JTAG.

**Wiring:** camera composite out → *Video In* jack; VGA monitor → VGA port; `KEY[0]` resets.

| Control / indicator | Function |
|---|---|
| `KEY[0]` | Reset (also pulses the decoder reset) |
| `SW[0]` | Contrast stretch on the detector input (BT.656 16–235 → 0–255) |
| `LEDR[9]` | Decoder locked to a valid video signal |
| `LEDR[8:2]` | Scene brightness bar |
| `LEDR[1]` / `LEDR[0]` | Face detected this sweep / detection held ~1 s |
| `HEX1:HEX0` | Average luma |

---

## Resource utilisation

Cyclone V `5CSEMA5F31C6`, from the Fitter:

| Resource | Used | Available | % |
|---|---|---|---|
| ALMs | 770 | 32,070 | 2% |
| Block memory (bits) | ~1.79 M | 4,065,280 | 44% |
| M10K blocks | 247 | 397 | 62% |
| DSP blocks | 4 | 87 | 5% |

Logic usage is negligible because the cascade needs only adders and comparators. Memory dominates:
the 640×240 display buffer (~1.2 Mbit) and the 2,913 × 166-bit weight ROM account for nearly all of
it. There is substantial headroom for a deeper pipeline or a larger search region.

> Numbers are from the most recent full compile; re-run the Fitter after modifying the design.

---

## Limitations and next steps

Stated plainly, because they are design-scope choices rather than bugs:

- **Two scales only.** The detector slides a 24×24 window over a 64×64 region, so it scans at
  sampling strides 1 and 2. A third scale would need 72 pixels of room and the region is 64. A face
  outside that size band is invisible — in practice the subject must sit at roughly the right
  distance. The correct fix is an **image pyramid** (repeatedly downscale the frame and rescan each
  level), which requires full-frame storage and a resampler.
- **No variance normalisation.** OpenCV normalises each window by its standard deviation; this
  implementation bakes in a nominal value (σ = 50), so accuracy degrades under uneven lighting. The
  documented v2 upgrade is a squared integral image — the Python reference already has the
  `use_variance` path implemented for comparison.
- **Central region only.** Detection covers a fixed central window of the frame, not the full scene.
- **Grayscale.** Only luma is used; chroma is discarded.
- **Single-buffered display.** A faint tear band may drift slowly across the image.

---

## Design notes

Two decisions shaped the project more than the rest:

**No Qsys / no soft processor.** An earlier iteration relied on an Avalon bus master copying pixels
through a Qsys system into SDRAM. That was replaced with direct BT.656 capture into on-chip M10K.
The design became self-contained, synthesisable from plain RTL, and far easier to reason about — and
total memory use is comparable, since the framebuffer cost is paid either way.

**Faithful ROM records over compact encoding.** Weak classifiers are stored as explicit rectangle
records (166 bits each) rather than a compact "feature kind" encoding. This costs roughly five times
the ROM but keeps a one-to-one correspondence with the OpenCV XML, which is what makes bit-exact
verification against the Python model possible.

A third decision was to keep the video path conservative. An early VGA implementation synthesised
the 25 MHz pixel clock by toggling a register off the 50 MHz board clock instead of using a PLL. It
simulated correctly and failed on hardware — the monitor never achieved a stable lock, and the
picture rolled. The working design drives the entire display path from a true PLL clock, which is
the one place where "correct in simulation" and "correct in silicon" diverged sharply.

---

## References

- Viola, P. and Jones, M. — *Rapid Object Detection using a Boosted Cascade of Simple Features*, CVPR 2001
- OpenCV `haarcascade_frontalface_default.xml` (BSD-licensed cascade parameters)
- Analog Devices ADV7180 datasheet — composite decoder, ITU-R BT.656 output
- Terasic DE1-SoC User Manual — pin assignments and board reference designs
