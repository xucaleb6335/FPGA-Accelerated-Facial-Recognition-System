# FPGA-Accelerated Face Detection

Real-time Viola-Jones face detection on a Terasic DE1-SoC, written in SystemVerilog.
A composite camera feeds the board, the live picture goes out to a VGA monitor, and a
25-stage Haar cascade runs on the center of the frame. There is no soft processor or
HPS software involved. Everything from the video decoder to the box on the screen is RTL.

| | |
|---|---|
| Board | Terasic DE1-SoC (Cyclone V `5CSEMA5F31C6`) |
| Language | SystemVerilog-2012 |
| Tools | Quartus Prime 24.1 Lite, Questa Intel FPGA Starter, Icarus Verilog 12 |
| Video in | Composite -> ADV7180 -> ITU-R BT.656 |
| Video out | VGA 640x480 @ 60 Hz through the ADV7123 DAC |
| Classifier | OpenCV `haarcascade_frontalface_default` (25 stages, 2913 weak classifiers) |

## Demo

<!-- Drag the .mp4 into a GitHub issue comment, copy the user-attachments URL it
     generates, and paste it on its own line here. -->

> **[ demo video ]**

The detector scans the middle of the camera image. The box on screen turns green when it
finds a face and is red otherwise. `LEDR[0]` shows the same thing on the board.

## Architecture

### Top level

Three clocks. The camera side runs on the decoder's 27 MHz clock, the display runs on a
25 MHz PLL output, and the detector runs on the 50 MHz board clock. The two frame buffers
are dual-clock M10K RAMs, and that's where the domain crossings happen. The only other
crossing is the one-bit "face found" signal, which goes through a 2-FF synchronizer.

```
          27 MHz (TD_CLK27)          |  25 MHz (vga_pll)
                                     |
 camera ---> ADV7180 ---BT.656--->  itu656_brightness
            (set up over I2C        |  finds SAV/EAV codes, pulls out luma,
             by i2c_config)         |  tracks row/col
                                    |
                        +-----------+--------------------+
                        |                                |
                        v                                |
                  frame_buffer  640x240x8 -------------->|---> vga_controller ---> overlay ---> VGA
                  (one field, line-doubled on read)      |     640x480 timing      ^
                                                         |                         | box color
                        +--------------------------------+                         |
                        |                                                          |
                        v  only the center 256x256 of the screen,                  |
                  decimate + contrast stretch    sampled down to 64x64             |
                        |                                                          |
                        v                                                          |
                  FrameBuffer64  64x64x8                                           |
  ----------------------|--------------------------------------------------------  |
          50 MHz        v                                                          |
                  FaceScanner ---> HaarDetectorCore ---> detected ---> 1 s hold ---+
                  (moves the       (one window,                        + 2-FF sync
                   24x24 window)    face / not face)
```

### Inside the detector

`FaceScanner` walks a 24x24 window across the 64x64 image at two scales (sampling every
pixel, then every other pixel), and starts `HaarDetectorCore` once per position. The core
does two things in a row for each window.

```
                    start (x, y, stride)
                            |
                            v
  +------------------------ HaarDetectorCore ----------------------------+
  |                                                                      |
  |   1) LOAD                                                            |
  |      read 24x24 pixels  <---- FrameBuffer64                          |
  |              |                                                       |
  |              v                                                       |
  |      IntegralImage     25x25 summed-area table, built as the pixels  |
  |                        stream in, stored in 4 copies of M10K so 4    |
  |                        corners can be read in the same cycle         |
  |              ^                                                       |
  |              | 4 corner reads per rectangle                          |
  |   2) RUN     |                                                       |
  |      WeakClassifierEval    up to 3 weighted rectangles -> feature    |
  |              ^             compare to threshold -> left/right leaf   |
  |              |                   |                                   |
  |      StageRom                    v                                   |
  |      2913 x 166-bit       CascadeSequencer                           |
  |      one record per       adds up the leaves for each stage, checks  |
  |      weak classifier      against the stage threshold; first failed  |
  |                           stage rejects the window                   |
  +--------------------------------------+-------------------------------+
                                         |
                                         v
                           is_face, stage_reached
```

Background windows usually fail in the first few stages, so the average cost per window is
much lower than the 2913-classifier worst case. That early exit is the whole reason a
cascade is practical here.

### Why the integral image

With a summed-area table, the sum of any rectangle in the window is four lookups:
`D - B - C + A`. A Haar feature is two or three rectangle sums with integer weights, so
evaluating one weak classifier is a handful of adds and a compare, regardless of how big
the rectangles are. No multipliers are needed in the feature path.

### Fixed point

The cascade thresholds are pre-scaled to integers (`K = 576 * 50 = 28800`, window area
times a fixed standard deviation) and leaf values are Q16.16. The Python reference model,
the ROM exporter and the RTL all use this same format, which is what lets the testbenches
compare hardware and software bit for bit.

## Verification

The RTL is checked against a Python reference model, but they never run together. Python
writes stimulus and expected results to `.hex` files, and the SystemVerilog testbenches
load them with `$readmemh`:

```
software/python/reference/haar_reference.py      Viola-Jones reference model
        |  gen_*_vector.py
        v
sim/vectors/*.hex                                 stimulus + expected output
        |  $readmemh
        v
sim/unit/tb_*.sv                                  drive the RTL and compare
```

The same Python code (`gen_stage_rom.py`) also generates the weight ROM the hardware
loads, so both sides start from one copy of the cascade.

| Testbench | Checks |
|---|---|
| `tb_intg_img` | Summed-area table at stride 1 and 2, all 625 entries, with stalls on the pixel interface |
| `tb_weak_eval` | One weak classifier, bit-exact against the Python output |
| `tb_detector` | Full 25-stage cascade: same face decision and same rejection stage as Python |
| `tb_detector_bram` | Same as above but reading through the real M10K frame buffer |
| `tb_scanner` | Sliding-window sweep finds the face at the expected position |
| `tb_rect_sum_comb` | Four-corner rectangle sum |
| `tb_window` | Line-buffered 3x3 sliding window over two frames with random gaps |
| `tb_relu_sat`, `tb_max_pool`, `tb_signed_mult3`, `tb_adder_tree` | CNN datapath building blocks |

There is also a small UVM environment for the rectangle-sum block in `sim/uvm/`, for
Questa.

Running them:

```bash
./scripts/sim.sh                 # everything, Icarus, about a second
./scripts/sim.sh detector        # one test
```

On Windows, `scripts/sim.ps1` does the same thing and `scripts/wave.ps1 <name>` opens the
waveform in Questa. CI runs `sim.sh` on every push (`.github/workflows/sim.yml`).

If you change the cascade or the reference model, regenerate the vectors first:

```bash
python software/python/export/gen_stage_rom.py
python software/python/export/gen_stage_rom.py --reduced 5 \
       --outdir sim/vectors/reduced --hexref sim/vectors/reduced/weak_classifiers.hex
python software/python/reference/gen_eval_vector.py
python software/python/reference/gen_window_vector.py
python software/python/reference/gen_scan_vector.py
```

## Repository layout

```
hardware/
  haar/detector/        FaceScanner, HaarDetectorCore, CascadeSequencer,
                        WeakClassifierEval, StageRom          <- what the board runs
  haar/integral_image/  IntegralImage with its FSM and M10K storage
  haar/primitives/      rectangle-sum blocks
  haar/cascade_stage/   first version of the cascade (pipelined ctrl/dpath per stage).
                        Replaced by detector/, not in the Quartus project.
  cnn/primitives/       multiplier, adder tree, ReLU, max pool, line-buffer window
  system/               video and display: itu656_brightness, frame_buffer,
                        vga_controller, vga_pll, i2c_config, FrameBuffer64, seg7
quartus/                board top (DE1_SoC_Camera_Test.sv), pins (.qsf), timing (.sdc)
sim/unit/               self-checking testbenches
sim/uvm/                UVM testbench for the rectangle sum
sim/vectors/            generated vectors and the weight ROM (weak_classifiers.hex)
software/python/        cascade parser, ROM exporter, reference model, vector generators
scripts/                sim.sh / sim.ps1 (Icarus), wave.ps1 / qsim.ps1 (Questa)
```

`hardware/system/` also has a few early bring-up modules (`VideoCaptureBT656`, `VgaCore`,
`VgaFrameBuffer`, `HexDigit`) that aren't used by the current top level.

## Building for the board

Simulation only needs Icarus. Use that for anything RTL related, since a full Quartus
compile takes several minutes.

For the board (Quartus Prime Lite, device `5CSEMA5F31C6`):

1. Open `quartus/DE1_SoC_Top.qpf`. The top-level entity is `DE1_SoC_Camera_Test`.
2. The project already lists the source files. The detector modules come in through
   `` `include ``, so only the top-level ones are in the `.qsf`.
3. The `.qsf` sets the Verilog macro `WC_INIT_HEX="../sim/vectors/weak_classifiers.hex"`,
   which is how the weight ROM gets its contents. If the ROM comes up empty, check this.
4. Make sure `DE1_SoC_Camera_Test.sdc` is in the project. Without the clock constraints the
   fit is unreliable.
5. Compile and program `output_files/*.sof` over JTAG.

Plug the camera's composite output into the Video In jack and a monitor into the VGA port.

| Control | What it does |
|---|---|
| `KEY[0]` | Reset (also resets the decoder) |
| `SW[0]` | Contrast stretch on the detector input (16-235 -> 0-255) |
| `LEDR[9]` | Decoder is locked to a video signal |
| `LEDR[8:2]` | Scene brightness |
| `LEDR[1]` / `LEDR[0]` | Face found this sweep / held for about 1 s |
| `HEX1:HEX0` | Average luma |

## Resource use

From the Fitter report, Cyclone V `5CSEMA5F31C6`:

| Resource | Used | Available | % |
|---|---|---|---|
| ALMs | 770 | 32,070 | 2% |
| Block memory bits | ~1.79 M | 4,065,280 | 44% |
| M10K blocks | 247 | 397 | 62% |
| DSP blocks | 4 | 87 | 5% |

Logic is tiny because the cascade is just adders and comparators. Memory is what fills
up: the 640x240 display buffer is about 1.2 Mbit and the weight ROM is most of the rest.

## Limitations

- Two scales only. A 24x24 window fits in the 64x64 region at stride 1 and 2, and stride 3
  would need 72 pixels. Faces much bigger or smaller than that range won't be detected,
  so the person has to sit at about the right distance. An image pyramid would fix this
  but needs full-frame storage and a resampler.
- No variance normalization. OpenCV divides each window by its standard deviation. Here
  it's fixed at 50, so uneven lighting hurts accuracy. A squared integral image would fix
  it, and the Python model already has a `use_variance` option to compare against.
- Only the center of the frame is searched.
- Grayscale only. Chroma is dropped.
- The display buffer is single-buffered, so a faint tear line sometimes drifts down the
  screen.

## Design notes

The first version used a Qsys system with an Avalon master copying pixels into SDRAM.
I replaced it with direct BT.656 capture into M10K. It's simpler to read, it's plain RTL
with no generated IP besides the PLL, and memory use came out about the same since the
frame buffer has to exist either way.

Weak classifiers are stored as full rectangle records (166 bits each) instead of a
compressed feature encoding. That costs about 5x the ROM, but each ROM entry maps
directly to one entry in the OpenCV XML, which made bit-exact checking against Python
much easier to debug.

The first VGA version made the 25 MHz pixel clock by toggling a register off the 50 MHz
clock. It simulated fine and then rolled on the monitor. Moving the whole display path
onto a real PLL clock fixed it. That was the one place where passing simulation didn't
mean working hardware.

## References

See [references.md](references.md).
