$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    $compileArgs = @(
        "-Wall",
        "-o", "sim/sim_out.vvp",
        "rtl/datapath_ma.v",
        "rtl/controlpath_ma.v",
        "rtl/top_mul_add.v",
        "tb/tb_top_mul_add.v"
    )

    $compileLog = @(& iverilog @compileArgs 2>&1)
    if ($LASTEXITCODE -ne 0 -or $compileLog.Count -gt 0) {
        $compileLog | Write-Output
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        throw "iverilog reported $($compileLog.Count) warning(s)/error(s)."
    }

    $simLog = @(& vvp "sim/sim_out.vvp" 2>&1)
    if ($LASTEXITCODE -ne 0) {
        $simLog | Write-Output
        exit $LASTEXITCODE
    }

    $header = @(
        "# Command: iverilog -Wall -o sim/sim_out.vvp rtl/datapath_ma.v rtl/controlpath_ma.v rtl/top_mul_add.v tb/tb_top_mul_add.v",
        "# Compile Warnings/Errors: $($compileLog.Count)",
        "# Execution: vvp sim/sim_out.vvp",
        ""
    )
    $transcript = @($header + $compileLog + $simLog)
    [System.IO.File]::WriteAllLines((Join-Path $repoRoot "sim\sim_transcript.txt"), $transcript, [System.Text.UTF8Encoding]::new($false))
    $transcript | Write-Output
}
finally {
    Pop-Location
}
