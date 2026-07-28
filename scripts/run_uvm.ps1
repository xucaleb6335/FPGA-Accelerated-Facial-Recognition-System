<#
.SYNOPSIS
    Compile and run the UVM testbench(es) under Questa / ModelSim.

    UVM does NOT run under Icarus Verilog -- it needs a simulator that ships
    the UVM base class library (Questa, ModelSim with UVM, VCS, or Xcelium).
    This script targets Questa/ModelSim (vlib/vlog/vsim), which is the flow
    implied by the repo .gitignore (vsim.wlf, modelsim.ini, transcript).

    The Icarus runner (scripts\sim.ps1) is unaffected; the sim\uvm\ tree is
    never handed to iverilog.

    The one UVM testbench in this project drives rect_sum_comb (the integral-
    image rectangle-sum primitive). Expect on success:
      "TEST PASSED -- 200 transactions, 0 mismatches".

.EXAMPLE
    .\scripts\run_uvm.ps1                         # rect_test, UVM_MEDIUM
    .\scripts\run_uvm.ps1 -Verbosity UVM_HIGH     # per-transaction logging
    .\scripts\run_uvm.ps1 -Gui                    # interactive vsim

.NOTES
    If 'uvm_macros.svh' or 'uvm_pkg' is not found at compile time, your
    install needs its UVM path made explicit. Either:
      * add  +incdir+$env:UVM_HOME\src  and compile $env:UVM_HOME\src\uvm.sv, or
      * use Questa's built-in flow (recent versions auto-resolve UVM 1.2).
    ModelSim - Intel FPGA *Starter* Edition does not include UVM; use Questa.
#>
param(
    [string] $Test      = "rect_test",
    [string] $Verbosity = "UVM_MEDIUM",
    [switch] $Gui
)

$ErrorActionPreference = "Continue"

$Root   = Split-Path $PSScriptRoot -Parent
$OutDir = Join-Path $Root "sim\out"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Resolve Questa/ModelSim tools from PATH.
$Vlib = (Get-Command vlib -ErrorAction SilentlyContinue).Source
$Vlog = (Get-Command vlog -ErrorAction SilentlyContinue).Source
$Vsim = (Get-Command vsim -ErrorAction SilentlyContinue).Source

if (-not $Vlog -or -not $Vsim) {
    Write-Error "Questa/ModelSim (vlog/vsim) not found on PATH. UVM cannot run under Icarus; open a Questa shell or add its bin to PATH."
    exit 1
}

# Compile order matters: DUT, then interface, then package, then top.
$Sources = @(
    "hardware/haar/primitives/rect_sum_comb.sv",
    "sim/uvm/rect_sum_if.sv",
    "sim/uvm/rect_sum_uvm_pkg.sv",
    "sim/uvm/tb_rect_sum_uvm.sv"
)

Push-Location $Root
try {
    $WorkLib = ($OutDir + "\work_uvm") -replace '\\', '/'

    & $Vlib $WorkLib
    if ($LASTEXITCODE -ne 0) { Write-Host "vlib FAIL" -ForegroundColor Red; exit 1 }

    # -mfcu: single compilation unit so `include "uvm_macros.svh" is visible
    #        across files. -L mtiUvm links Questa's precompiled UVM library.
    $vlogArgs = @("-sv", "-mfcu", "-work", $WorkLib,
                  "-L", "mtiUvm", "-suppress", "2263") + $Sources
    & $Vlog @vlogArgs
    if ($LASTEXITCODE -ne 0) { Write-Host "vlog FAIL" -ForegroundColor Red; exit 1 }

    if ($Gui) {
        & $Vsim -work $WorkLib -L mtiUvm -voptargs="+acc" tb_rect_sum_uvm `
            +UVM_TESTNAME=$Test +UVM_VERBOSITY=$Verbosity
    } else {
        & $Vsim -c -work $WorkLib -L mtiUvm tb_rect_sum_uvm `
            +UVM_TESTNAME=$Test +UVM_VERBOSITY=$Verbosity `
            -do "run -all; quit -f"
    }
}
finally {
    Pop-Location
}
