#!/usr/bin/env bash
# Run iverilog unit simulations from Git Bash or MSYS2 shell.
# Usage:
#   ./scripts/sim.sh                   # all testbenches
#   ./scripts/sim.sh relu_sat          # one testbench
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/sim/out"
mkdir -p "$OUT"

IVERILOG="/mingw64/bin/iverilog"
VVP="/mingw64/bin/vvp"

if [[ ! -x "$IVERILOG" ]]; then
    echo "iverilog not found at $IVERILOG"
    echo "Install: pacman -S mingw-w64-x86_64-iverilog"
    exit 1
fi

declare -A SRCS
SRCS[relu_sat]="hardware/cnn/primitives/relu_sat.sv"
SRCS[max_pool]="hardware/cnn/primitives/max_pool.sv"
SRCS[signed_mult3]="hardware/cnn/primitives/signed_mult3.sv"
SRCS[adder_tree]="hardware/cnn/primitives/adder_tree.sv"
SRCS[window]="hardware/cnn/primitives/window.sv"
SRCS[rect_sum_comb]="hardware/haar/primitives/RectangleCombSum.sv"
SRCS[intg_img]="hardware/haar/integral_image/IntegralImage.sv hardware/haar/primitives/RectangleCombSum.sv"

ALL=(relu_sat max_pool signed_mult3 adder_tree window rect_sum_comb intg_img)

PASS=0; FAIL=0

run_one() {
    local name=$1
    echo ""
    echo "--- $name ---"

    if [[ -z "${SRCS[$name]+x}" ]]; then
        echo "  SKIP: no source mapping for '$name'"
        ((FAIL++)); return
    fi

    local tb="$ROOT/sim/unit/tb_${name}.sv"
    local vvp_out="$OUT/tb_${name}.vvp"

    if [[ ! -f "$tb" ]]; then
        echo "  SKIP: testbench not found: $tb"
        ((FAIL++)); return
    fi

    # shellcheck disable=SC2086
    "$IVERILOG" -g2012 -Wall -Wno-timescale \
        -o "$vvp_out" \
        ${SRCS[$name]} "$tb" || { echo "  COMPILE FAIL"; ((FAIL++)); return; }

    "$VVP" "$vvp_out" || { echo "  SIM FAIL"; ((FAIL++)); return; }
    ((PASS++))
}

if [[ $# -gt 0 ]]; then
    run_one "$1"
else
    for n in "${ALL[@]}"; do run_one "$n"; done
fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
