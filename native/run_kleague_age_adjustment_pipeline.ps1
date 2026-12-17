[CmdletBinding()]
param(
    [string]$Python = "python"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$LogDir = Join-Path $RepoRoot "Log"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogPath = Join-Path $LogDir ("kleague_final_attribute_pipeline_{0}.log" -f (Get-Date -Format "yyyyMMdd_HHmmss"))

Push-Location $RepoRoot
try {
    Start-Transcript -Path $LogPath -Force | Out-Null
    Write-Host "[1/3] Convert final frozen master CSV to nested staging JSON"
    & $Python "tools/convert_fm27_kleague_csv.py"
    if ($LASTEXITCODE -ne 0) {
        throw "convert_fm27_kleague_csv.py failed with exit code $LASTEXITCODE"
    }

    Write-Host "[2/3] Build runtime player/team JSON from frozen staging data"
    & $Python "tools/build_fm27_runtime_database.py"
    if ($LASTEXITCODE -ne 0) {
        throw "build_fm27_runtime_database.py failed with exit code $LASTEXITCODE"
    }

    Write-Host "[3/3] Audit frozen master, staging, and runtime database integrity"
    & $Python "tools/audit_fm27_runtime_database.py"
    if ($LASTEXITCODE -ne 0) {
        throw "audit_fm27_runtime_database.py failed with exit code $LASTEXITCODE"
    }

    Write-Host "[PASS] Final frozen attribute pipeline and runtime integrity audit completed."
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
