<#
.SYNOPSIS
    Run iverilog unit simulations with zero Quartus dependency.

.EXAMPLE
    .\scripts\sim.ps1                       # run all testbenches
    .\scripts\sim.ps1 detector              # run one testbench
    .\scripts\sim.ps1 weak_eval,detector    # run several

.NOTES
    The Haar detector testbenches consume golden vectors produced by the Python
    reference/exporter. Regenerate them first if missing:
      python software/python/export/gen_stage_rom.py
      python software/python/export/gen_stage_rom.py --reduced 5 `
             --outdir sim/vectors/reduced --hexref sim/vectors/reduced/weak_classifiers.hex
      python software/python/reference/gen_eval_vector.py
      python software/python/reference/gen_window_vector.py
      python software/python/reference/gen_scan_vector.py
#>
param(
    [string[]]$TB = @()
)

$ErrorActionPreference = "Continue"

$Root   = Split-Path $PSScriptRoot -Parent
$OutDir = Join-Path $Root "sim\out"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$Iverilog = "C:\msys64\mingw64\bin\iverilog.exe"
$Vvp      = "C:\msys64\mingw64\bin\vvp.exe"

if (-not (Test-Path $Iverilog)) {
    Write-Error "iverilog not found at $Iverilog. Install via: C:\msys64\usr\bin\pacman.exe -S mingw-w64-x86_64-iverilog"
    exit 1
}

# Include dirs applied to every build.
$IncCommon = @("sim/vectors", "hardware/haar/integral_image", "hardware/haar/detector")

# Per-TB: Src (RTL + helper files), optional Inc (searched before $IncCommon).
$Sources = [ordered]@{
    relu_sat      = @{ Src = @("hardware/cnn/primitives/relu_sat.sv") }
    max_pool      = @{ Src = @("hardware/cnn/primitives/max_pool.sv") }
    signed_mult3  = @{ Src = @("hardware/cnn/primitives/signed_mult3.sv") }
    adder_tree    = @{ Src = @("hardware/cnn/primitives/adder_tree.sv") }
    window        = @{ Src = @("hardware/cnn/primitives/window.sv") }
    rect_sum_comb = @{ Src = @("hardware/haar/primitives/rect_sum_comb.sv") }
    intg_img      = @{ Src = @() }   # tb `includes IntegralImage.sv itself
    weak_eval     = @{ Src = @("hardware/haar/detector/WeakClassifierEval.sv") }
    detector      = @{ Src = @("hardware/haar/detector/HaarDetectorCore.sv",
                               "sim/unit/FrameMemModel.sv") }
    detector_bram = @{ Src = @("hardware/haar/detector/HaarDetectorCore.sv",
                               "hardware/system/FrameBuffer64.sv") }
    # The RTL `include`s the FULL rom package by relative path; compiling the
    # REDUCED package FIRST here makes its header guard win, so the FULL include
    # is skipped and the scanner runs against the small 5-stage cascade (fast).
    scanner       = @{ Src = @("sim/vectors/reduced/haar_cascade_rom_pkg.sv",
                               "hardware/haar/detector/FaceScanner.sv",
                               "sim/unit/FrameMemModel.sv") }
}

$ToRun = if ($TB.Count -gt 0) { $TB } else { $Sources.Keys }

$pass = 0; $fail = 0

Push-Location $Root
try {
    foreach ($name in $ToRun) {
        Write-Host "`n--- $name ---" -ForegroundColor Cyan

        if (-not $Sources.Contains($name)) {
            Write-Host "  SKIP: no source mapping for '$name'" -ForegroundColor Yellow
            $fail++; continue
        }

        $cfg     = $Sources[$name]
        $tbFile  = "sim/unit/tb_$name.sv"
        $vvpFile = ($OutDir + "\tb_$name.vvp") -replace '\\', '/'

        if (-not (Test-Path $tbFile)) {
            Write-Host "  SKIP: testbench not found: $tbFile" -ForegroundColor Yellow
            $fail++; continue
        }

        $incDirs = @()
        if ($cfg.Inc) { $incDirs += $cfg.Inc }
        $incDirs += $IncCommon
        $incArgs = @()
        foreach ($d in $incDirs) { $incArgs += @("-I", $d) }

        $ivArgs = @("-g2012", "-Wall", "-Wno-timescale") + $incArgs +
                  @("-s", "tb_$name", "-o", $vvpFile) + $cfg.Src + @($tbFile)

        & $Iverilog @ivArgs 2>&1 | Where-Object { $_ -notmatch 'sorry:' }
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  COMPILE FAIL" -ForegroundColor Red
            $fail++; continue
        }

        $simOut = & $Vvp ($vvpFile -replace '/', '\') 2>&1
        $simOut | Where-Object { $_ -notmatch 'sorry:' } | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0 -or ($simOut -match 'FAIL')) {
            Write-Host "  SIM FAIL" -ForegroundColor Red
            $fail++
        } else {
            $pass++
        }
    }
} finally {
    Pop-Location
}

Write-Host ""
$color = if ($fail -eq 0) { "Green" } else { "Red" }
Write-Host "Results: $pass passed, $fail failed" -ForegroundColor $color
exit $fail
