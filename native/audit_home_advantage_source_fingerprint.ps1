param(
    [string]$OutputPath = "Log/home_advantage_source_fingerprint.txt"
)
$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$targetFiles = @(
    "vendor/open-football/src/core/src/match/engine/flow/context/score_reaction.rs",
    "vendor/open-football/src/core/src/match/engine/engine/tick/shape.rs",
    "vendor/open-football/src/core/src/match/engine/teamplay/coach/stance.rs",
    "vendor/open-football/src/core/src/match/engine/officiating/referee.rs",
    "vendor/open-football/src/core/src/match/engine/engine/run/lifecycle.rs",
    "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/skill/effective_skill.rs",
    "vendor/open-football/src/core/src/match/engine/player/events/players.rs"
)
$markers = @{
    "score_reaction.rs" = @("home_tactics_flat", "home_referee_flat")
    "shape.rs" = @("home_tactics_flat", "HomeAdvantageTacticsApplied")
    "stance.rs" = @("home_tactics_flat")
    "referee.rs" = @("home_referee_flat", "HomeAdvantageRefereeCall")
    "lifecycle.rs" = @("context.players.update_player(p.id, p.clone())", "HomeAdvantageSkillSync")
    "effective_skill.rs" = @("HomeAdvantageSkillApply", "HomeAdvantageSkillEffective")
    "players.rs" = @("HomeAdvantageRefereeOutcome")
}
Push-Location $repoRoot
try {
    $head = (& git rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw "git rev-parse HEAD failed." }
    $vendorHead = (& git -C "vendor/open-football" rev-parse HEAD 2>$null)
    if ($LASTEXITCODE -eq 0) {
        $vendorHead = $vendorHead.Trim()
    } else {
        $vendorHead = "NOT_A_SEPARATE_GIT_REPOSITORY"
    }
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("FC_Sim Home Advantage Source Fingerprint")
    $lines.Add("UTC=" + [DateTime]::UtcNow.ToString("o"))
    $lines.Add("REPO_HEAD=$head")
    $lines.Add("OPEN_FOOTBALL_HEAD=$vendorHead")
    $lines.Add("")
    $markerPresent = 0
    $markerMissing = 0
    foreach ($relative in $targetFiles) {
        $full = Join-Path $repoRoot ($relative -replace "/", "\")
        if (-not (Test-Path -LiteralPath $full)) { throw "Required source file missing: $relative" }
        $hash = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        $lines.Add("FILE=$relative")
        $lines.Add("SHA256=$hash")
        $leaf = [System.IO.Path]::GetFileName($relative)
        $source = [System.IO.File]::ReadAllText($full)
        foreach ($marker in $markers[$leaf]) {
            if ($source.Contains($marker)) {
                $lines.Add("MARKER_PRESENT=$leaf::$marker")
                $markerPresent++
            } else {
                $lines.Add("MARKER_ABSENT=$leaf::$marker")
                $markerMissing++
            }
        }
        $lines.Add("")
    }
    $status = (& git status --short -- $targetFiles 2>&1) -join [Environment]::NewLine
    if ([string]::IsNullOrWhiteSpace($status)) { $status = "CLEAN" }
    $lines.Add("TARGET_SOURCE_WORKTREE_STATUS=$status")
    $lines.Add("MARKER_PRESENT_COUNT=$markerPresent")
    $lines.Add("MARKER_ABSENT_COUNT=$markerMissing")
    if ($markerMissing -eq 0) {
        $lines.Add("SOURCE_PATCH_SIGNATURE=DETECTED")
    } else {
        $lines.Add("SOURCE_PATCH_SIGNATURE=PARTIAL_OR_CHANGED")
    }
    $lines.Add("NOTE=This is a source fingerprint, not proof that two historical runs used identical source.")
    $lines.Add("NOTE=Compare REPO_HEAD, OPEN_FOOTBALL_HEAD, and all seven SHA256 values between runs.")
    $outputFull = Join-Path $repoRoot $OutputPath
    $outputDir = Split-Path -Parent $outputFull
    if ($outputDir -and -not (Test-Path -LiteralPath $outputDir)) {
        New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
    }
    $lines | Set-Content -LiteralPath $outputFull -Encoding UTF8
    $lines | ForEach-Object { Write-Host $_ }
    Write-Host "[PASS] Source fingerprint written to $OutputPath"
}
finally { Pop-Location }
