param(
    [switch]$Prepare
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$logDir = Join-Path $repoRoot "Log"

$arms = @(
    "all_on",
    "all_flat",
    "skill_only",
    "tactics_only",
    "referee_only",
    "swapped_on",
    "swapped_flat"
)
$seeds = @("seed01", "seed02", "seed03")
$expected = foreach ($arm in $arms) {
    foreach ($seed in $seeds) {
        "home_advantage_decomp_{0}_{1}.txt" -f $arm, $seed
    }
}

if (-not (Test-Path $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}

if ($Prepare) {
    foreach ($name in $expected) {
        $path = Join-Path $logDir $name
        foreach ($candidate in @($path, "$path.stdout.tmp", "$path.stderr.tmp")) {
            if (Test-Path $candidate) {
                Remove-Item $candidate -Force
            }
        }
    }
    Write-Host "[HomeAdvantageLogCheck] Prepared a clean run; removed stale logs for all 21 expected matches."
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

Write-Host ""
Write-Host "============================================================"
Write-Host "HOME ADVANTAGE DECOMPOSITION LOG VERIFICATION"
Write-Host "============================================================"

foreach ($name in $expected) {
    $path = Join-Path $logDir $name
    if (-not (Test-Path $path)) {
        Write-Host "[MISSING] $name"
        $missing++
        continue
    }

    $item = Get-Item $path
    if ($item.Length -le 0) {
        Write-Host "[EMPTY]   $name"
        $empty++
        continue
    }

    $raw = Get-Content -Path $path -Raw
    $hasSummary = $raw -match '\[FC_Sim\]\[StandaloneMatchSummary\]'
    $hasSetup = $raw -match '\[FC_Sim\]\[StandaloneMatchSetup\]'
    $hasHomeDiag = $raw -match '\[FC_Sim\]\[StandaloneHomeAdvantageDiag\]'
    $hasZeroExit = $raw -match '\[FC_Sim\]\[RunResult\] exit_code=0(?:\s|$)'
    $hasNonZeroExit = $raw -match '\[FC_Sim\]\[RunResult\] exit_code=(?!0(?:\s|$))'

    if (-not $hasSummary) {
        Write-Host "[NO SUMMARY] $name"
        $summaryMissing++
    }
    if (-not $hasSetup) {
        Write-Host "[NO SETUP]   $name"
        $setupMissing++
    }
    if (-not $hasHomeDiag) {
        Write-Host "[NO HOME DIAG] $name"
        $homeDiagMissing++
    }
    if (-not ($hasZeroExit -or $hasNonZeroExit)) {
        Write-Host "[NO EXIT]    $name"
        $exitMissing++
    }
    if ($hasNonZeroExit) {
        Write-Host "[FAILED]     $name"
        $failed++
    }

    if ($hasSummary -and $hasSetup -and $hasHomeDiag -and $hasZeroExit -and -not $hasNonZeroExit) {
        Write-Host "[OK]         $name ($($item.Length) bytes)"
        $valid++
    }
}

Write-Host ""
Write-Host ("Expected matches : {0}" -f $expected.Count)
Write-Host ("Valid summaries  : {0}" -f $valid)
Write-Host ("Missing logs     : {0}" -f $missing)
Write-Host ("Empty logs       : {0}" -f $empty)
Write-Host ("Missing summary  : {0}" -f $summaryMissing)
Write-Host ("Missing setup    : {0}" -f $setupMissing)
Write-Host ("Missing home diag: {0}" -f $homeDiagMissing)
Write-Host ("Missing exit tag : {0}" -f $exitMissing)
Write-Host ("Failed matches   : {0}" -f $failed)

if ($valid -eq 21 -and $missing -eq 0 -and $empty -eq 0 -and $summaryMissing -eq 0 -and $setupMissing -eq 0 -and $homeDiagMissing -eq 0 -and $exitMissing -eq 0 -and $failed -eq 0) {
    Write-Host "RESULT: ALL 21 LOGS VERIFIED"
    exit 0
}

Write-Host "RESULT: INCOMPLETE - DO NOT ANALYZE AS A COMPLETE 21-MATCH SET"
exit 1
