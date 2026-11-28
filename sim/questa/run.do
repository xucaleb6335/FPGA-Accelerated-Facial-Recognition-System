# ===========================================================================
# Questa GUI runner for the self-checking testbenches.
#
# Simulation top = a TESTBENCH, not the synthesis top DE1_SoC_Camera_Test
# (that expects a live camera stream and cannot be simulated). This compiles the
# testbench + its RTL as a SINGLE compilation unit (-mfcu) so the `include
# guards behave like Icarus, loads it, adds all signals to the Wave window, and
# runs to completion.
#
# HOW TO USE (in the Questa GUI):
#   1. File -> Change Directory -> the repo root
#      (...\FPGA-Accelerated-Facial-Recognition-System)
#   2. In the Transcript window type:   do sim/questa/run.do
#   3. Read the result in the Transcript (e.g. "PASS: detector matches reference")
#      and inspect the Wave window.
#
# To run a different test, change TB below to one of the names in SRC.
# ===========================================================================

set TB detector

# tb name -> root RTL/helper files (the `include chain pulls in the rest).
# Mirrors scripts/sim.ps1. `scanner` compiles the REDUCED rom package first so
# its header guard wins (small cascade -> fast sweep).
array set SRC {
    weak_eval     {hardware/haar/detector/WeakClassifierEval.sv}
    detector      {hardware/haar/detector/HaarDetectorCore.sv sim/unit/FrameMemModel.sv}
    detector_bram {hardware/haar/detector/HaarDetectorCore.sv hardware/system/FrameBuffer64.sv}
    scanner       {sim/vectors/reduced/haar_cascade_rom_pkg.sv hardware/haar/detector/FaceScanner.sv sim/unit/FrameMemModel.sv}
    rect_sum_comb {hardware/haar/primitives/rect_sum_comb.sv}
    relu_sat      {hardware/cnn/primitives/relu_sat.sv}
    max_pool      {hardware/cnn/primitives/max_pool.sv}
    signed_mult3  {hardware/cnn/primitives/signed_mult3.sv}
    adder_tree    {hardware/cnn/primitives/adder_tree.sv}
    window        {hardware/cnn/primitives/window.sv}
    intg_img      {}
}

if {![info exists SRC($TB)]} {
    error "Unknown TB '$TB'. Choose one of: [lsort [array names SRC]]"
}

# Fresh library, single-compilation-unit compile, load, wave, run.
if {[file exists work]} { vdel -all -lib work }
vlib work
eval vlog -sv -mfcu \
    +incdir+sim/vectors +incdir+hardware/haar/integral_image +incdir+hardware/haar/detector \
    $SRC($TB) sim/unit/tb_$TB.sv

vsim -voptargs=+acc work.tb_$TB
add wave -r /*
onfinish stop
run -all
wave zoom full
