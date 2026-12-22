$ErrorActionPreference = "Continue"

$godot = $env:GODOT_EXE
$projectRoot = $env:FC_SIM_SEASON1_PROJECT_ROOT
$logPath = $env:FC_SIM_SEASON1_LOG_FILE
if ([string]::IsNullOrWhiteSpace($godot) -or
    [string]::IsNullOrWhiteSpace($projectRoot) -or
    [string]::IsNullOrWhiteSpace($logPath)) {
    Write-Host "[FAIL] STAGE=POWERSHELL_SETUP EXIT_CODE=10 CAUSE=Missing Godot/project/log environment variables"
    exit 10
}

$writer = $null
$seen = 0
$kept = 0
$keeperSetTrackOmitted = 0
$exitCode = 1
try {
    $writer = [System.IO.StreamWriter]::new($logPath, $false, [System.Text.UTF8Encoding]::new($false))
    Write-Host "[INFO] Live filtered Godot log capture started."
    & $godot --headless --path $projectRoot "res://tools/run_season1_local.tscn" 2>&1 | ForEach-Object {
        $line = [string]$_
        $seen++
        if ($line -match '^\[FC_Sim\]\[KeeperSetTrack\]') {
            $keeperSetTrackOmitted++
            continue
        }
        $keep = $line -match '\[Season1\]|\[Season1Smoke\]|\[FixtureMatchRunner\].*DATE_SIMULATION_BATCH_COMPLETE|\[(TestDatabase|SeasonSchedule|PlayerCareerState|PlayerCareerStats|CareerProfile|GameState|LeagueStandings)\]|\[FC_Sim\]\[(KLeagueRoster|MatchTacticsMap|ShotDecisionConfig|MatchSetup|GoalkeeperTakeBallExitDiag|AttackCensus|ForwardShotDecisionDiag|ForwardShotDistanceBand|ForwardShotFactorByDistance|NativeEngineStage)\]|Godot Engine|ERROR|FAILED|WARNING|Parse Error'
        if ($keep) {
            Write-Host $line
            $writer.WriteLine($line)
            $writer.Flush()
            $kept++
        }
    }
    $exitCode = $LASTEXITCODE
    Write-Host "[INFO] GODOT_PROCESS_EXIT_CODE=$exitCode"
    if ($null -ne $writer) {
        $writer.WriteLine("[Season1] GODOT_PROCESS_EXIT_CODE=$exitCode")
        $writer.Flush()
    }
}
catch {
    $exceptionMessage = $_.Exception.ToString()
    Write-Host "[FAIL] STAGE=GODOT_PROCESS EXIT_CODE=11 CAUSE=$exceptionMessage"
    if ($null -ne $writer) {
        $writer.WriteLine("[Season1] GODOT_PIPELINE_EXCEPTION=$exceptionMessage")
        $writer.Flush()
    }
    $exitCode = 11
}
finally {
    if ($null -ne $writer) {
        $writer.WriteLine("[Season1] LOG_FILTER_SUMMARY kept=$kept total_seen=$seen omitted=$($seen - $kept) keeper_set_track_omitted=$keeperSetTrackOmitted")
        $writer.Dispose()
    }
}
Write-Host "[INFO] FILTERED_LOG=$logPath"
exit $exitCode
