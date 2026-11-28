#!/usr/bin/env bash
# Run the Icarus Verilog unit tests. Same test list as scripts/sim.ps1.
#
#   ./scripts/sim.sh                  # every testbench
#   ./scripts/sim.sh detector window  # just these
#
# Needs iverilog/vvp on PATH (apt install iverilog, brew install icarus-verilog,
# or pacman -S mingw-w64-x86_64-iverilog under MSYS2). Set IVERILOG / VVP to
# override. A test fails if it doesn't compile, exits non-zero, or prints FAIL.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/sim/out"
IVERILOG="${IVERILOG:-iverilog}"
VVP="${VVP:-vvp}"

if ! command -v "$IVERILOG" >/dev/null 2>&1; then
    echo "iverilog not found (tried '$IVERILOG'). Install Icarus Verilog 12 or set IVERILOG."
    exit 1
fi

# Search path for `include. The detector RTL pulls its submodules in this way,
# so each test only lists its top-level sources below.
INC=(-I sim/vectors -I hardware/haar/integral_image -I hardware/haar/detector)

declare -A SRCS=(
    [relu_sat]="hardware/cnn/primitives/relu_sat.sv"
    [max_pool]="hardware/cnn/primitives/max_pool.sv"
    [signed_mult3]="hardware/cnn/primitives/signed_mult3.sv"
    [adder_tree]="hardware/cnn/primitives/adder_tree.sv"
    [window]="hardware/cnn/primitives/window.sv"
    [rect_sum_comb]="hardware/haar/primitives/rect_sum_comb.sv"
    [intg_img]=""
    [weak_eval]="hardware/haar/detector/WeakClassifierEval.sv"
    [detector]="hardware/haar/detector/HaarDetectorCore.sv sim/unit/FrameMemModel.sv"
    [detector_bram]="hardware/haar/detector/HaarDetectorCore.sv hardware/system/FrameBuffer64.sv"
    # The reduced 5-stage ROM package is compiled first so its include guard
    # wins over the full 25-stage one. Keeps the scanner test short.
    [scanner]="sim/vectors/reduced/haar_cascade_rom_pkg.sv hardware/haar/detector/FaceScanner.sv sim/unit/FrameMemModel.sv"
)
ORDER=(relu_sat max_pool signed_mult3 adder_tree window rect_sum_comb
       intg_img weak_eval detector detector_bram scanner)

PASS=0
FAILED=()

run_one() {
    local name=$1
    local tb="sim/unit/tb_${name}.sv"
    local bin="$OUT/tb_${name}.vvp"
    local log="$OUT/tb_${name}.log"

    printf '%-14s ' "$name"
    if [[ -z "${SRCS[$name]+x}" || ! -f "$tb" ]]; then
        echo "unknown test"
        FAILED+=("$name"); return
    fi

    # shellcheck disable=SC2086
    if ! "$IVERILOG" -g2012 -Wall -Wno-timescale "${INC[@]}" -s "tb_${name}" \
            -o "$bin" ${SRCS[$name]} "$tb" >"$log" 2>&1; then
        echo "COMPILE FAIL (see $log)"
        FAILED+=("$name"); return
    fi

    if "$VVP" -n "$bin" >>"$log" 2>&1 && ! grep -q 'FAIL' "$log"; then
        echo "pass"
        PASS=$((PASS + 1))
    else
        echo "FAIL (see $log)"
        grep -m 5 'FAIL' "$log" | sed 's/^/    /'
        FAILED+=("$name")
    fi
}

cd "$ROOT" || exit 1
mkdir -p "$OUT"

if [[ $# -gt 0 ]]; then
    for n in "$@"; do run_one "$n"; done
else
    for n in "${ORDER[@]}"; do run_one "$n"; done
fi

echo
echo "$PASS passed, ${#FAILED[@]} failed${FAILED[*]:+ (${FAILED[*]})}"
[[ ${#FAILED[@]} -eq 0 ]]
