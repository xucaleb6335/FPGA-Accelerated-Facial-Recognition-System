<#
.SYNOPSIS
    Open a testbench's waveforms in Questa (ModelSim). Compiles the same RTL as
    scripts\sim.ps1 but under Questa, and launches the GUI with every signal
    already added and the run complete -- ready to inspect / screenshot.

.EXAMPLE
    .\scripts\wave.ps1                   # detector waveforms (GUI)
    .\scripts\wave.ps1 scanner           # scanner
    .\scripts\wave.ps1 detector_bram     # detector through the M10K frame buffer
    .\scripts\wave.ps1 detector -Batch   # headless: write sim\out\detector.wlf

.NOTES
    -mfcu = single compilation unit, so the `include guards behave exactly like
    Icarus (the whole design is one unit). -voptargs=+acc keeps signals visible
    in the Wave window; no $dumpvars needed in the testbench. `onfinish stop`
    keeps the GUI open when the testbench calls $finish.

    Needs Questa/ModelSim (vlib/vlog/vsim) on PATH -- open a Questa shell or add
    its bin directory. For the UVM testbench use scripts\run_uvm.ps1 instead.
#>
param(
    [string]$TB = "detector",
    [switch]$Batch
)

$ErrorActionPreference = "Continue"

$Root   = Split-Path $PSScriptRoot -Parent
$OutDir = Join-Path $Root "sim\out"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$Vlib = (Get-Command vlib -ErrorAction SilentlyContinue).Source
$Vlog = (Get-Command vlog -ErrorAction SilentlyContinue).Source
$Vsim = (Get-Command vsim -ErrorAction SilentlyContinue).Source
if (-not $Vlog -or -not $Vsim) {
    Write-Error "Questa/ModelSim (vlog/vsim) not on PATH. Open a Questa shell or add its bin to PATH."
    exit 1
}

# Include dirs: let the `include chain + ROM package resolve.
$Inc = @("sim/vectors", "hardware/haar/integral_image", "hardware/haar/detector", "sim/unit")

# Per-TB root sources. Keep in sync with scripts\sim.ps1 ($Sources). The `include
# chain pulls in sub-modules, so list only the root RTL file(s) + sim helpers.
$Map = [ordered]@{
    weak_eval     = @("hardware/haar/detector/WeakClassifierEval.sv")
    detector      = @("hardware/haar/detector/HaarDetectorCore.sv", "sim/unit/FrameMemModel.sv")
    detector_bram = @("hardware/haar/detector/HaarDetectorCore.sv", "hardware/system/FrameBuffer64.sv")
    scanner       = @("hardware/haar/detector/FaceScanner.sv",      "sim/unit/FrameMemModel.sv")
    rect_sum_comb = @("hardware/haar/primitives/rect_sum_comb.sv")
    intg_img      = @()
    window        = @("hardware/cnn/primitives/window.sv")
}

if (-not $Map.Contains($TB)) {
    Write-Error "No source mapping for '$TB'. Known: $($Map.Keys -join ', ')."
    exit 1
}
$tbFile = "sim/unit/tb_$TB.sv"
if (-not (Test-Path (Join-Path $Root $tbFile))) {
    Write-Error "Testbench not found: $tbFile"
    exit 1
}

Push-Location $Root
try {
    $work = ($OutDir + "\work_wave") -replace '\\', '/'
    & $Vlib $work 2>&1 | Out-Null

    $incArgs  = @($Inc | ForEach-Object { "+incdir+$_" })
    $vlogArgs = @("-sv", "-mfcu", "-work", $work) + $incArgs + $Map[$TB] + @($tbFile)
    & $Vlog @vlogArgs
    if ($LASTEXITCODE -ne 0) { Write-Host "vlog FAIL" -ForegroundColor Red; exit 1 }

    if ($Batch) {
        $wlf = ("$OutDir\$TB.wlf") -replace '\\', '/'
        & $Vsim -c -work $work -wlf $wlf "tb_$TB" `
            -do "add wave -r /*; run -all; quit -f"
        Write-Host "Waveform written: $wlf   (view later:  vsim -view $wlf)" -ForegroundColor Green
    } else {
        & $Vsim -gui -work $work -voptargs="+acc" "tb_$TB" `
            -do "onfinish stop; add wave -r /*; run -all; wave zoom full"
    }
}
finally {
    Pop-Location
}
