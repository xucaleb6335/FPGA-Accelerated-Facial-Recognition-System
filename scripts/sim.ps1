<#
.SYNOPSIS
    Run iverilog unit simulations with zero Quartus dependency.

.EXAMPLE
    .\scripts\sim.ps1                  # run all testbenches
    .\scripts\sim.ps1 relu_sat         # run one testbench
    .\scripts\sim.ps1 relu_sat,max_pool # run two testbenches
#>
param(
    [string[]]$TB = @()
)

$ErrorActionPreference = "Continue"

$Root   = Split-Path $PSScriptRoot -Parent
$OutDir = Join-Path $Root "sim\out"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# iverilog from MSYS2 mingw64
$Iverilog = "C:\msys64\mingw64\bin\iverilog.exe"
$Vvp      = "C:\msys64\mingw64\bin\vvp.exe"

if (-not (Test-Path $Iverilog)) {
    Write-Error "iverilog not found at $Iverilog. Install via: C:\msys64\usr\bin\pacman.exe -S mingw-w64-x86_64-iverilog"
    exit 1
}

# Map: TB name -> RTL source files (relative to project root, forward slashes for iverilog)
$Sources = [ordered]@{
    relu_sat      = @("hardware/cnn/primitives/relu_sat.sv")
    max_pool      = @("hardware/cnn/primitives/max_pool.sv")
    signed_mult3  = @("hardware/cnn/primitives/signed_mult3.sv")
    adder_tree    = @("hardware/cnn/primitives/adder_tree.sv")
    window        = @("hardware/cnn/primitives/window.sv")
    rect_sum_comb = @("hardware/haar/primitives/RectangleCombSum.sv")
    intg_img      = @("hardware/haar/integral_image/IntegralImage.sv", "hardware/haar/primitives/RectangleCombSum.sv")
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

        $tbFile  = "sim/unit/tb_$name.sv"
        $vvpFile = ($OutDir + "\tb_$name.vvp") -replace '\\', '/'

        if (-not (Test-Path $tbFile)) {
            Write-Host "  SKIP: testbench not found: $tbFile" -ForegroundColor Yellow
            $fail++; continue
        }

        # Build argument list — all paths relative to Root so spaces in the
        # parent directory don't reach iverilog's argument parser.
        $srcList = $Sources[$name]
        $ivArgs  = @("-g2012", "-Wall", "-Wno-timescale",
                     "-o", $vvpFile) + $srcList + @($tbFile)

        & $Iverilog @ivArgs 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  COMPILE FAIL" -ForegroundColor Red
            $fail++; continue
        }

        & $Vvp ($vvpFile -replace '/', '\') 2>&1
        if ($LASTEXITCODE -ne 0) {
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
