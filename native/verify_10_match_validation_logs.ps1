[CmdletBinding()]
param([switch]$Prepare)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$logDir = Join-Path $repoRoot "Log"
$names = 1..10 | ForEach-Object { "match_validation_10_{0:D2}.txt" -f $_ }

[System.IO.Directory]::CreateDirectory($logDir) | Out-Null

if ($Prepare) {
    foreach ($name in $names) {
        $path = Join-Path $logDir $name
        foreach ($candidate in @($path, "$path.stdout.txt", "$path.stderr.txt")) {
            if (Test-Path -LiteralPath $candidate) {
                Remove-Item -LiteralPath $candidate -Force
            }
        }
    }
    Write-Host "[MatchValidation10] Prepared clean output paths for 10 matches."
    exit 0
}

$valid = 0
$missing = 0
$empty = 0
$summaryMissing = 0
$setupMissing = 0
$homeDiagMissing = 0
$exitMissing = 0
$failed = 0
$badSummary = 0

Write-Host ""
Write-Host "============================================================"
Write-Host "FC_SIM 10-MATCH BASELINE VALIDATION"
Write-Host "============================================================"

foreach ($name in $names) {
    $path = Join-Path $logDir $name
    if (-not (Test-Path -LiteralPath $path)) {
        Write-Host "[MISSING] $name"
        $missing++
        continue
    }

    $item = Get-Item -LiteralPath $path
    if ($item.Length -le 0) {
        Write-Host "[EMPTY] $name"
        $empty++
        continue
    }

    $raw = [System.IO.File]::ReadAllText($path)
    $hasSummary = $raw -match '\[FC_Sim\]\[StandaloneMatchSummary\]'
    $hasSetup = $raw -match '\[FC_Sim\]\[StandaloneMatchSetup\]'
    $hasHomeDiag = $raw -match '\[FC_Sim\]\[StandaloneHomeAdvantageDiag\]'
    $hasZeroExit = $raw -match '\[FC_Sim\]\[RunResult\] exit_code=0(?:\s|$)'
    $hasNonZeroExit = $raw -match '\[FC_Sim\]\[RunResult\] exit_code=(?!0(?:\s|$))'
    $summary = [regex]::Match($raw, '\[FC_Sim\]\[StandaloneMatchSummary\].*')
    $hasValidScore = $false
    if ($summary.Success) {
        $hasValidScore = $summary.Value -match 'score=\d+-\d+'
        $hasValidScore = $hasValidScore -and ($summary.Value -match 'duration_ms=\d+')
    }

    if (-not $hasSummary) { $summaryMissing++; Write-Host "[NO SUMMARY] $name" }
    if (-not $hasSetup) { $setupMissing++; Write-Host "[NO SETUP] $name" }
    if (-not $hasHomeDiag) { $homeDiagMissing++; Write-Host "[NO HOME DIAG] $name" }
    if (-not ($hasZeroExit -or $hasNonZeroExit)) { $exitMissing++; Write-Host "[NO EXIT] $name" }
    if ($hasNonZeroExit) { $failed++; Write-Host "[FAILED] $name" }
    if ($hasSummary -and -not $hasValidScore) { $badSummary++; Write-Host "[BAD SUMMARY] $name" }

    if ($hasSummary -and $hasSetup -and $hasHomeDiag -and $hasZeroExit -and -not $hasNonZeroExit -and $hasValidScore) {
        Write-Host ("[OK] {0} ({1} bytes) {2}" -f $name, $item.Length, $summary.Value)
        $valid++
    }
}

Write-Host ""
Write-Host ("Expected matches : {0}" -f $names.Count)
Write-Host ("Valid matches    : {0}" -f $valid)
Write-Host ("Missing logs     : {0}" -f $missing)
Write-Host ("Empty logs       : {0}" -f $empty)
Write-Host ("Missing summary  : {0}" -f $summaryMissing)
Write-Host ("Missing setup    : {0}" -f $setupMissing)
Write-Host ("Missing home diag: {0}" -f $homeDiagMissing)
Write-Host ("Missing exit tag : {0}" -f $exitMissing)
Write-Host ("Failed matches   : {0}" -f $failed)
Write-Host ("Invalid summary  : {0}" -f $badSummary)

if ($valid -eq 10 -and $missing -eq 0 -and $empty -eq 0 -and $summaryMissing -eq 0 -and $setupMissing -eq 0 -and $homeDiagMissing -eq 0 -and $exitMissing -eq 0 -and $failed -eq 0 -and $badSummary -eq 0) {
    Write-Host "RESULT: ALL 10 MATCH LOGS VERIFIED"
    exit 0
}

Write-Host "RESULT: INCOMPLETE - DO NOT TREAT AS A COMPLETE 10-MATCH SET"
exit 1
