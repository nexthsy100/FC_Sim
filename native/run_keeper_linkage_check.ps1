param(
    [string]$HomeTeam = "SUWON_BLUEWINGS",
    [string]$AwayTeam = "FC_SEOUL",
    [string]$MatchId = "keeper-linkage-check",
    [UInt64]$Seed = 12345
)
$ErrorActionPreference = "Stop"
Write-Host "[진행률 0%] Keeper linkage 진단 초기화"
$projectRoot = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $projectRoot "native\target\release\open_football_standalone.exe"
$logDir = Join-Path $projectRoot "Log"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$reportPath = Join-Path $logDir "$MatchId-linkage.txt"
$rawOut = Join-Path $logDir "$MatchId.stdout.tmp"
$rawErr = Join-Path $logDir "$MatchId.stderr.tmp"
if (!(Test-Path -LiteralPath $exe)) { throw "Standalone executable not found: $exe. Build open_football_standalone first." }
if ($HomeTeam -eq $AwayTeam) { throw "HomeTeam and AwayTeam must be different." }
Write-Host "[진행률 20%] 경기 실행 준비 완료"
Write-Host "[진행률 30%] 경기 시뮬레이션 실행 중 (엔진에서 실시간 완료 카운터를 제공하지 않아 진행 중 단계로 표시)"
$process = Start-Process -FilePath $exe -ArgumentList @($HomeTeam, $AwayTeam, $MatchId, [string]$Seed) -WorkingDirectory $projectRoot -NoNewWindow -PassThru -Wait -RedirectStandardOutput $rawOut -RedirectStandardError $rawErr
$process.Refresh()
$processExitCode = [int]$process.ExitCode
Write-Host "[진행률 60%] 경기 시뮬레이션 종료 - 로그 분석 시작"
$beyond = [System.Collections.Generic.List[object]]::new()
$reaction = [System.Collections.Generic.List[object]]::new()
$states = [System.Collections.Generic.List[object]]::new()
$summaryLines = [System.Collections.Generic.List[string]]::new()
$patterns = @{
    Beyond = '\[FC_Sim\]\[KeeperBeyondReach\] shot_key=([^ ]+) tick=(\d+) shooter_id=(\d+) keeper_id=(\d+) keeper_state=(\S+).*?gap=(-?[\d.]+) reach=(-?[\d.]+) lateral_error=(-?[\d.]+).*?keeper_x=(-?[\d.]+) keeper_y=(-?[\d.]+)'
    Reaction = '\[FC_Sim\]\[KeeperShotTrack\] shot_key=(\S+) shot_tick=(\d+) shooter_id=(\d+) keeper_id=(\d+)'
    State = '\[FC_Sim\]\[KeeperShotStateTrack\] shot_key=(\S+) shot_tick=(\d+) shooter_id=(\d+) keeper_id=(\d+) keeper_state=(.*?) keeper_x=(-?[\d.]+) keeper_y=(-?[\d.]+)$'
}
try {
    Write-Host "[진행률 65%] 원본 로그에서 골키퍼 이벤트 추출 중"
    foreach ($sourcePath in @($rawOut, $rawErr)) {
        if (!(Test-Path -LiteralPath $sourcePath)) { continue }
        foreach ($line in [System.IO.File]::ReadLines($sourcePath)) {
            if ($line -match '\[FC_Sim\]\[(StandaloneMatchSummary|StandaloneKeeperSaveDiag)\]') { $summaryLines.Add($line) }
            $m = [regex]::Match($line, $patterns.Beyond)
            if ($m.Success) {
                $beyond.Add([PSCustomObject]@{ ShotKey=$m.Groups[1].Value; Tick=[UInt64]$m.Groups[2].Value; ShooterId=[UInt32]$m.Groups[3].Value; KeeperId=[UInt32]$m.Groups[4].Value; KeeperState=$m.Groups[5].Value; Gap=$m.Groups[6].Value; Reach=$m.Groups[7].Value; LateralError=$m.Groups[8].Value; KeeperX=$m.Groups[9].Value; KeeperY=$m.Groups[10].Value })
            }
            $m = [regex]::Match($line, $patterns.Reaction)
            if ($m.Success) {
                $reaction.Add([PSCustomObject]@{ ShotKey=$m.Groups[1].Value; Tick=[UInt64]$m.Groups[2].Value; ShooterId=[UInt32]$m.Groups[3].Value; KeeperId=[UInt32]$m.Groups[4].Value })
            }
            $m = [regex]::Match($line, $patterns.State)
            if ($m.Success) {
                $states.Add([PSCustomObject]@{ ShotKey=$m.Groups[1].Value; Tick=[UInt64]$m.Groups[2].Value; ShooterId=[UInt32]$m.Groups[3].Value; KeeperId=[UInt32]$m.Groups[4].Value; KeeperState=$m.Groups[5].Value })
            }
        }
    }
    Write-Host "[진행률 75%] BeyondReach 이벤트 연결성 분석 중"
    $report = [System.Collections.Generic.List[string]]::new()
    $report.Add("KEEPER_LINKAGE_CHECK")
    $report.Add("Match=$HomeTeam vs $AwayTeam")
    $report.Add("MatchId=$MatchId Seed=$Seed")
    $report.Add("ProcessExitCode=$processExitCode")
    $report.Add("BeyondReachRows=$($beyond.Count)")
    $report.Add("KeeperShotTrackRows=$($reaction.Count)")
    $report.Add("KeeperShotStateTrackRows=$($states.Count)")
    foreach ($line in $summaryLines) { $report.Add($line) }
    if ($beyond.Count -eq 0) {
        $report.Add("RESULT=NO_BEYOND_REACH_EVENTS_IN_THIS_MATCH")
        $report.Add("NOTE=No BeyondReach event was available to test the identity join; trace emission counts above are still valid.")
    } else {
        $matchedReaction = 0
        $matchedStateOnly = 0
        $selfContained = 0
        $duplicateIdentity = 0
        $report.Add("")
        $report.Add("BEYONDREACH_LINKS")
        foreach ($event in $beyond) {
            $eventTick = [UInt64]$event.Tick
            $eventShooter = [UInt32]$event.ShooterId
            $eventKeeper = [UInt32]$event.KeeperId
            $reactionRows = @($reaction | Where-Object {
                [UInt64]$_.Tick -eq $eventTick -and [UInt32]$_.ShooterId -eq $eventShooter -and [UInt32]$_.KeeperId -eq $eventKeeper
            })
            $stateRows = @($states | Where-Object {
                [UInt64]$_.Tick -eq $eventTick -and [UInt32]$_.ShooterId -eq $eventShooter -and [UInt32]$_.KeeperId -eq $eventKeeper
            })
            $stateNames = @($stateRows | Select-Object -ExpandProperty KeeperState -Unique) -join "|"
            $status = if ($reactionRows.Count -gt 0) { "MATCHED_REACTION_TRACE" } elseif ($stateRows.Count -gt 0) { "MATCHED_STATE_TRACE_ONLY" } else { "BEYOND_REACH_EVENT_SELF_CONTAINED" }
            switch ($status) {
                "MATCHED_REACTION_TRACE" { $matchedReaction++ }
                "MATCHED_STATE_TRACE_ONLY" { $matchedStateOnly++ }
                default { $selfContained++ }
            }
            if ($reactionRows.Count -gt 1 -or $stateRows.Count -gt 1) { $duplicateIdentity++ }
            $report.Add(("ShotKey={0} Tick={1} Shooter={2} Keeper={3} BeyondState={4} KeeperX={5} KeeperY={6} Gap={7} Reach={8} LateralError={9} ReactionRows={10} StateRows={11} States={12} Link={13}" -f $event.ShotKey,$event.Tick,$event.ShooterId,$event.KeeperId,$event.KeeperState,$event.KeeperX,$event.KeeperY,$event.Gap,$event.Reach,$event.LateralError,$reactionRows.Count,$stateRows.Count,$stateNames,$status))
        }
        $report.Add("")
        $report.Add("MatchedReactionTrace=$matchedReaction")
        $report.Add("MatchedStateTraceOnly=$matchedStateOnly")
        $report.Add("SelfContainedBeyondReachEvents=$selfContained")
        $report.Add("DuplicateTraceIdentity=$duplicateIdentity")
        if ($duplicateIdentity -eq 0) { $report.Add("RESULT=LINKAGE_PASS") } else { $report.Add("RESULT=LINKAGE_REVIEW_REQUIRED") }
    }
    $report.Add("RawDiagnosticFiles=deleted_after_processing")
    Write-Host "[진행률 90%] 진단 보고서 저장 중"
    [System.IO.File]::WriteAllLines($reportPath, $report, [System.Text.UTF8Encoding]::new($false))
}
finally {
    Remove-Item -LiteralPath $rawOut, $rawErr -Force -ErrorAction SilentlyContinue
}
$sizeMB = [math]::Round((Get-Item -LiteralPath $reportPath).Length / 1MB, 3)
Write-Host "[진행률 95%] 결과 및 로그 크기 확인"
Write-Host "Report: $reportPath"
Write-Host "ReportSizeMB=$sizeMB"
Write-Host "BeyondReach=$($beyond.Count) ReactionTrace=$($reaction.Count) StateTrace=$($states.Count)"
Write-Host "ProcessExitCode=$processExitCode"
if ($sizeMB -ge 10) { throw "Keeper linkage report exceeded 10 MB." }
if ($processExitCode -ne 0) { throw "Standalone match exited with code $processExitCode." }
Get-Content -LiteralPath $reportPath
Write-Host "[진행률 100%] Keeper linkage 진단 완료"
