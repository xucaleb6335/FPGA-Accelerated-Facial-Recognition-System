<#
.SYNOPSIS
    Run the self-checking testbenches under Questa / ModelSim (console/batch).
    The Questa equivalent of scripts\sim.ps1 -- same tests, same PASS/FAIL report,
    compiled + run by vlog/vsim instead of Icarus.

.EXAMPLE
    .\scripts\qsim.ps1                      # run every testbench
    .\scripts\qsim.ps1 detector            # run one
    .\scripts\qsim.ps1 weak_eval,scanner   # several

.NOTES
    LICENSING: this uses `vsim -c` (batch), which the free Questa/ModelSim Intel
    FPGA *Starter* Edition does NOT license (GUI only) -- you'll get a license
    checkout error. On the Starter Edition, use `scripts\sim.ps1` (Icarus) for
    terminal regression and `do sim/questa/run.do` in the GUI for Questa.

    Needs Questa/ModelSim (vlib/vlog/vsim) on PATH. Two ways to get them:
      * Start menu -> open the "Questa Intel FPGA" / "ModelSim" command prompt, OR
      * add the tool's bin dir to PATH for this shell, e.g. (adjust to your install):
          $env:PATH = "C:\intelFPGA\24.1\questa_fse\win64;" + $env:PATH
        (the folder that contains vsim.exe). Check with:  (Get-Command vsim).Source

    -mfcu = one compilation unit, so the `include guards behave exactly like
    Icarus. For waveforms use scripts\wave.ps1; for the UVM test scripts\run_uvm.ps1.
#>
param(
    [string[]]$TB = @()
)

$ErrorActionPreference = "Continue"

$Root   = Split-Path $PSScriptRoot -Parent
$OutDir = Join-Path $Root "sim\out"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$Vlib = (Get-Command vlib -ErrorAction SilentlyContinue).Source
$Vlog = (Get-Command vlog -ErrorAction SilentlyContinue).Source
$Vsim = (Get-Command vsim -ErrorAction SilentlyContinue).Source
if (-not $Vlib -or -not $Vlog -or -not $Vsim) {
    Write-Host "Questa/ModelSim (vlib/vlog/vsim) not found on PATH." -ForegroundColor Red
    Write-Host "Open the Questa/ModelSim command prompt, or add the tool bin to PATH, e.g.:"
    Write-Host '  $env:PATH = "C:\intelFPGA\24.1\questa_fse\win64;" + $env:PATH'
    exit 1
}

# +incdir dirs: resolve the `include chain + ROM package. Mirrors sim.ps1.
$Inc = @("sim/vectors", "hardware/haar/integral_image", "hardware/haar/detector")

# Per-TB root sources -- mirror scripts\sim.ps1 ($Sources). The `include chain
# pulls in sub-modules, so list only the root RTL + sim helpers. `scanner`
# pre-compiles the REDUCED rom package first so its guard wins (small, fast).
$Sources = [ordered]@{
    relu_sat      = @("hardware/cnn/primitives/relu_sat.sv")
    max_pool      = @("hardware/cnn/primitives/max_pool.sv")
    signed_mult3  = @("hardware/cnn/primitives/signed_mult3.sv")
    adder_tree    = @("hardware/cnn/primitives/adder_tree.sv")
    window        = @("hardware/cnn/primitives/window.sv")
    rect_sum_comb = @("hardware/haar/primitives/rect_sum_comb.sv")
    intg_img      = @()
    weak_eval     = @("hardware/haar/detector/WeakClassifierEval.sv")
    detector      = @("hardware/haar/detector/HaarDetectorCore.sv", "sim/unit/FrameMemModel.sv")
    detector_bram = @("hardware/haar/detector/HaarDetectorCore.sv", "hardware/system/FrameBuffer64.sv")
    scanner       = @("sim/vectors/reduced/haar_cascade_rom_pkg.sv",
                      "hardware/haar/detector/FaceScanner.sv", "sim/unit/FrameMemModel.sv")
}

$ToRun = if ($TB.Count -gt 0) { $TB } else { $Sources.Keys }
$pass = 0; $fail = 0

Push-Location $Root
try {
    # One work library, recreated fresh so no stale modules linger between runs.
    $work = ($OutDir + "\work_qsim") -replace '\\', '/'
    if (Test-Path $work) { Remove-Item -Recurse -Force $work }
    & $Vlib $work 2>&1 | Out-Null

    foreach ($name in $ToRun) {
        Write-Host "`n--- $name ---" -ForegroundColor Cyan

        if (-not $Sources.Contains($name)) {
            Write-Host "  SKIP: no source mapping for '$name'" -ForegroundColor Yellow
            $fail++; continue
        }
        $tbFile = "sim/unit/tb_$name.sv"
        if (-not (Test-Path $tbFile)) {
            Write-Host "  SKIP: testbench not found: $tbFile" -ForegroundColor Yellow
            $fail++; continue
        }

        # --- compile ---
        $incArgs  = @($Inc | ForEach-Object { "+incdir+$_" })
        $vlogArgs = @("-sv", "-mfcu", "-work", $work) + $incArgs + $Sources[$name] + @($tbFile)
        $vlogOut  = & $Vlog @vlogArgs 2>&1
        if ($LASTEXITCODE -ne 0) {
            $vlogOut | ForEach-Object { Write-Host $_ }
            Write-Host "  COMPILE FAIL" -ForegroundColor Red
            $fail++; continue
        }

        # --- run (write the transcript to a log, then parse it) ---
        $log = ("$OutDir\qsim_$name.log") -replace '\\', '/'
        & $Vsim -c -work $work -l $log "tb_$name" -do "onfinish exit; run -all; quit -f" | Out-Null

        $simOut = if (Test-Path $log) { Get-Content $log } else { @() }
        # Echo the meaningful lines (the testbench's own output).
        $simOut | Where-Object { $_ -match 'PASS|FAIL|RTL:|GOLDEN|is_face|detected|leaf_val|max\{|in=|TIMEOUT|Fatal|Error:' } |
            ForEach-Object { Write-Host "  $_" }

        $hasPass = [bool]($simOut -cmatch 'PASS')
        $hasFail = [bool]($simOut -cmatch 'FAIL') -or [bool]($simOut -match '\*\* (Fatal|Error)')
        if ($hasPass -and -not $hasFail) {
            $pass++
        } else {
            Write-Host "  SIM FAIL" -ForegroundColor Red
            $fail++
        }
    }
}
finally {
    Pop-Location
}

Write-Host ""
$color = if ($fail -eq 0) { "Green" } else { "Red" }
Write-Host "Results: $pass passed, $fail failed" -ForegroundColor $color
exit $fail
