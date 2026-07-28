# Build, Simulate & Synthesize — working guide

How to iterate on this project fast, view waveforms, and produce a bitstream —
without paying the full Quartus compile every time.

## The one mental model: two loops

| Loop | Tool | Time | Use it for |
|---|---|---|---|
| **Fast (inner)** | Icarus Verilog — `scripts\sim.ps1` | **seconds** | Every RTL change. Correctness, regressions, debugging. |
| **Wave (inner)** | Questa — `scripts\wave.ps1` | ~10–30 s | Seeing *why* something fails; portfolio screenshots. |
| **Slow (outer)** | Quartus Prime | **minutes** | Only to produce the `.sof` bitstream for the board. |

**Rule of thumb: never iterate in Quartus.** Do all development against the
simulator (it proves bit-exact equivalence to the Python model), and only open
Quartus when the sim is green and you actually want to program the board.

---

## A. Fast loop — Icarus simulation (`scripts\sim.ps1`)

```powershell
.\scripts\sim.ps1                    # run every testbench
.\scripts\sim.ps1 detector           # run one
.\scripts\sim.ps1 weak_eval,scanner  # run several
```

Exit code 0 = all passed. Each Haar test checks the RTL **bit-for-bit against the
Python reference model**, so a "PASS" is exact agreement, not a tolerance.

| Test | Proves |
|---|---|
| `rect_sum_comb` | rectangle arithmetic `br−tr−bl+tl` |
| `weak_eval` | one real weak classifier vs. the Python oracle (leaf value exact) |
| `detector` | integral image + full 25-stage cascade vs. oracle (face **and** reject stage) |
| `detector_bram` | the detector reading through the real M10K `FrameBuffer64` + read shim — **bit-identical** to `detector` |
| `scanner` | 64×64 sliding-window sweep locates a passing window |

**Why it's fast:** Icarus just elaborates + runs the event simulation. No
synthesis, no place-and-route. A single test is well under a second.

### Regenerating the golden vectors
The Haar tests consume `$readmemh` vectors produced by the Python model. Rebuild
them if you change the cascade, fixed-point contract, or a test frame:

```powershell
python software/python/export/gen_stage_rom.py
python software/python/export/gen_stage_rom.py --reduced 5 `
       --outdir sim/vectors/reduced --hexref sim/vectors/reduced/weak_classifiers.hex
python software/python/reference/gen_eval_vector.py
python software/python/reference/gen_window_vector.py
python software/python/reference/gen_scan_vector.py
```

### Adding a new testbench
1. Write `sim/unit/tb_<name>.sv` — self-checking, end with `PASS`/`FAIL` +
   `$fatal(1)` on mismatch.
2. Register it in `scripts\sim.ps1` under `$Sources`: map `<name>` to the RTL
   files it needs (the `` `include `` chain pulls in sub-modules automatically —
   list only the *root* RTL file + any sim helpers like `FrameMemModel.sv`).

---

## A2. Same tests under Questa (`scripts\qsim.ps1`)

The Questa equivalent of `sim.ps1` — same testbenches, same PASS/FAIL report, but
compiled and run by `vlog`/`vsim`. Useful to confirm the design behaves identically
under the vendor simulator (and to back the "verified in Questa" claim).

> **Licensing (read this first):** the free **Questa/ModelSim Intel FPGA Starter
> Edition** licenses the **GUI** but **not command-line batch** (`vsim -c`). So
> `qsim.ps1`, `wave.ps1 -Batch`, and the batch part of `run_uvm.ps1` will fail with
> a license error on that edition, even though the GUI works. On the Starter
> Edition:
> - **Terminal regression → use `sim.ps1` (Icarus)** — free, no license, and it
>   passes the same 10/10. That is the intended fast loop anyway.
> - **Questa → drive it from the GUI**: `do sim/questa/run.do` (§B / the `.do`
>   loads, waves, and runs a testbench in one shot).
>
> `qsim.ps1` below is for machines with a **full** Questa license (or if a plain
> `vsim -c tb …` works from your *Questa command prompt*). If it errors on license
> checkout, that's the edition limit, not a setup mistake — use Icarus + the GUI.

**Questa setup (once per shell).** You need `vlib`/`vlog`/`vsim` on PATH — either:
- open the **"Questa Intel FPGA"** (or **"ModelSim"**) **command prompt** from the
  Start menu (it sets PATH for you), or
- add the tool's `bin` dir to PATH in your current PowerShell (adjust to your install):
  ```powershell
  $env:PATH = "C:\intelFPGA\24.1\questa_fse\win64;" + $env:PATH
  (Get-Command vsim).Source     # verify it resolves
  ```
  The folder is the one containing `vsim.exe` — under your Quartus/Questa install,
  typically `...\questa_fse\win64` (or `questa_fe\win64`).

**Run:**
```powershell
.\scripts\qsim.ps1                     # all self-checking tests
.\scripts\qsim.ps1 detector            # one
.\scripts\qsim.ps1 weak_eval,scanner   # several
```
Exit code 0 = all passed (same convention as `sim.ps1`).

**The manual commands** (what the script does for one test — useful to run by hand):
```powershell
vlib work
vlog -sv -mfcu +incdir+sim/vectors+hardware/haar/integral_image+hardware/haar/detector `
     hardware/haar/detector/HaarDetectorCore.sv sim/unit/FrameMemModel.sv sim/unit/tb_detector.sv
vsim -c work.tb_detector -do "onfinish exit; run -all; quit -f"
# expect in the transcript:  PASS: detector matches reference
```
Run these from the **repo root** (so the `$readmemh` vector paths like
`sim/vectors/window/frame.hex` resolve). `-mfcu` compiles all files as one unit so
the `` `include `` guards work; `+incdir` lets the include chain resolve.

---

## B. Waveforms — Questa (`scripts\wave.ps1`)

```powershell
.\scripts\wave.ps1                   # detector waveforms (GUI)
.\scripts\wave.ps1 scanner           # scanner
.\scripts\wave.ps1 detector_bram     # detector through the M10K frame buffer
.\scripts\wave.ps1 detector -Batch   # headless: writes sim\out\detector.wlf
```

The GUI opens with **every signal added** and the run already complete —
zoom/scroll to inspect. Great for portfolio screenshots (e.g. the cascade
rejecting a window at a stage boundary, or the integral-image load handshake).

**What it does under the hood** (if you'd rather type it):
```powershell
vlib work
vlog -sv -mfcu +incdir+sim/vectors+hardware/haar/integral_image+hardware/haar/detector `
     hardware/haar/detector/HaarDetectorCore.sv sim/unit/FrameMemModel.sv sim/unit/tb_detector.sv
vsim -voptargs="+acc" tb_detector -do "onfinish stop; add wave -r /*; run -all"
```
`-mfcu` = single compilation unit, so the `` `include `` guards behave exactly
like Icarus. `-voptargs=+acc` keeps signals visible in the Wave window.

---

## C. UVM testbench — Questa (`scripts\run_uvm.ps1`)

```powershell
.\scripts\run_uvm.ps1                     # expect: TEST PASSED -- 200 transactions, 0 mismatches
.\scripts\run_uvm.ps1 -Gui                # interactive, with waves
.\scripts\run_uvm.ps1 -Verbosity UVM_HIGH # per-transaction logging
```
This drives the rectangle-sum primitive with the standard UVM component stack
(sequence → driver → monitor → scoreboard). UVM needs Questa's class library — it
does **not** run under Icarus.

---

## D. Slow loop — Quartus synthesis / bitstream

You only do this to program the board. Start from the **proven Terasic camera
bring-up project** (`cameratest`) — its `.qsf`/`.sdc`/`.qpf` already have the
correct pin-out and produce a `.sof`. Then adjust the source-file list.

### D.1 The `` `include `` gotcha (why your file list matters)
Icarus compiles all files as **one** unit, so `` `include `` + include-guards work
perfectly. Quartus compiles each project file as its **own** unit, so the guards
**don't** carry across files: if a file is *both* added to the project *and*
`` `include ``d by another, its module/package is defined **twice** → compile
error. (That's the error you hit.)

**So with the includes reinstated, add ONLY the "root" files below.** The
`` `include `` chain pulls in everything else. Do **not** add the included files.

### D.2 Files to add to the Quartus project (the 6 roots)
```
quartus/DE1_SoC_Camera_Test.sv          ← set as Top-Level Entity
hardware/system/i2c_config.sv
hardware/system/VideoCaptureBT656.sv
hardware/system/FrameBuffer64.sv
hardware/system/HexDigit.sv
hardware/haar/detector/FaceScanner.sv   ← pulls in the whole detector via `include
```

**Pulled in automatically (do NOT add):**
`HaarDetectorCore, CascadeSequencer, StageRom, WeakClassifierEval, IntegralImage,
IntegralImageFSM, IntegralImageM10K, integral_image_pkg, haar_cascade_rom_pkg`.

Dependency tree (what each root drags in):
```
DE1_SoC_Camera_Test.sv
├── i2c_config.sv            (added)
├── VideoCaptureBT656.sv     (added)
├── FrameBuffer64.sv         (added)
├── HexDigit.sv              (added)
└── FaceScanner.sv           (added)
    └── `include HaarDetectorCore.sv
        ├── `include ../integral_image/IntegralImage.sv
        │   ├── `include integral_image_pkg.sv
        │   ├── `include IntegralImageFSM.sv
        │   └── `include IntegralImageM10K.sv
        └── `include CascadeSequencer.sv
            ├── `include ../../../sim/vectors/haar_cascade_rom_pkg.sv   (relative path)
            ├── `include StageRom.sv
            └── `include WeakClassifierEval.sv
```

> **Include paths, resolved:** every `` `include `` uses a path relative to the
> file doing the including — `../integral_image/IntegralImage.sv`,
> `../../../sim/vectors/haar_cascade_rom_pkg.sv`, etc. Quartus resolves includes
> relative to each source file, so **no search path / library setting is needed**.
> (Icarus resolves relative to `-I` dirs instead, which `scripts\sim.ps1`
> supplies — so the same files build under both tools.)

### D.3 One project setting to add — the ROM data path
`StageRom` initializes the weight ROM with `$readmemh(`` `WC_INIT_HEX ``)`. If you
don't define `` `WC_INIT_HEX `` it falls back to the sim-relative `WC_INIT_FILE`
(`"sim/vectors/weak_classifiers.hex"`, correct when the *sim* runs from the repo
root). Quartus runs from the `quartus/` project dir, so that path misses — you get
a **warning** (not an error) and the ROM ends up empty, so the design compiles but
never detects a face. Fix it one of two ways:

- **Verilog macro (clean):** Assignments → Settings → *Verilog HDL Input* →
  *Verilog macro* → add **Name** `WC_INIT_HEX`, **Setting**
  `"../sim/vectors/weak_classifiers.hex"` (keep the quotes — `$readmemh` needs a
  string literal). Equivalent `.qsf` line, if you edit it yourself:
  `set_global_assignment -name VERILOG_MACRO "WC_INIT_HEX=\"../sim/vectors/weak_classifiers.hex\""`
- **Copy (zero settings):** put a copy of `weak_classifiers.hex` at
  `quartus/sim/vectors/weak_classifiers.hex` so the default path resolves from the
  project dir. Simplest, but re-copy if you regenerate the ROM.

### D.4 Iterating in Quartus WITHOUT a full compile
A full compile (Analysis & Synthesis → Fitter → Assembler → STA) is what's slow.
To just catch RTL errors, run the early stages only:
- **Processing → Start → Start Analysis & Elaboration** (`Ctrl+K`) — parses and
  elaborates the hierarchy in seconds. Catches syntax, port, and missing-module
  errors. Do this after any RTL edit before a full compile.
- **Processing → Start → Start Analysis & Synthesis** (`Ctrl+K` is A&E; use the
  menu for A&S) — adds synthesis; still far cheaper than the Fitter.
- Only run **Start Compilation** (`Ctrl+L`) when you actually want the `.sof`.
- The **RTL Viewer** (Tools → Netlist Viewers) after A&S is a great portfolio
  visual — it shows your schematic (FSMs, the 4 M10K banks, the datapath).

### D.5 Alternative: fully-flat file list (no includes)
If you'd rather add *all* files to Quartus (like you had it) and not think about
roots, the trade is: strip the `` `include `` lines and instead list every file in
both Quartus **and** `scripts\sim.ps1` (each tb's `Src` must then name every RTL
file it needs). That's the other valid style — one flat list per tool, zero
include magic. Say the word and I'll convert the repo to it; this guide assumes
the include-based layout you asked to keep.

---

## Typical day
```powershell
# edit RTL ...
.\scripts\sim.ps1 detector          # < 1 s — is it still correct?
.\scripts\wave.ps1 detector         # look at the waveform if it broke
# ... green? only now:
# Quartus: Ctrl+K (elaborate) → Start Compilation → program the .sof
```
