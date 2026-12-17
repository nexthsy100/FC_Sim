[CmdletBinding()]
param(
    [string]$Python = "python"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$LogDir = Join-Path $RepoRoot "Log"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogPath = Join-Path $LogDir ("kleague_age_adjustment_pipeline_{0}.log" -f (Get-Date -Format "yyyyMMdd_HHmmss"))

Push-Location $RepoRoot
try {
    Start-Transcript -Path $LogPath -Force | Out-Null
    Write-Host "[1/4] Convert age-adjusted master CSV to nested staging JSON"
    & $Python "tools/convert_fm27_kleague_csv.py"
    if ($LASTEXITCODE -ne 0) {
        throw "convert_fm27_kleague_csv.py failed with exit code $LASTEXITCODE"
    }

    Write-Host "[2/4] Build runtime player/team JSON from staging"
    & $Python "tools/build_fm27_runtime_database.py"
    if ($LASTEXITCODE -ne 0) {
        throw "build_fm27_runtime_database.py failed with exit code $LASTEXITCODE"
    }

    Write-Host "[3/4] Audit the 347 age-adjusted/mean-estimated players"
    & $Python "tools/audit_kleague_age_adjustments.py"
    if ($LASTEXITCODE -ne 0) {
        throw "audit_kleague_age_adjustments.py failed with exit code $LASTEXITCODE"
    }

    Write-Host "[4/4] Audit master, staging, and runtime database integrity"
    & $Python "tools/audit_fm27_runtime_database.py"
    if ($LASTEXITCODE -ne 0) {
        throw "audit_fm27_runtime_database.py failed with exit code $LASTEXITCODE"
    }

    Write-Host "[PASS] Age-adjustment data pipeline and runtime integrity audits completed."
    Write-Host "Log: $LogPath"
}
catch {
    Write-Error $_
    Write-Host "Pipeline stopped. Log: $LogPath"
    exit 1
}
finally {
    try { Stop-Transcript | Out-Null } catch {}
    Pop-Location
}
