param(
    [string]$HomeTeam = "SUWON_FC",
    [string]$AwayTeam = "JEONBUK_MOTORS",
    [string]$MatchId = "keeper-reach-correlation-001",
    [UInt64]$Seed = 2027121801
)
$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $projectRoot
$logDir = Join-Path $projectRoot "Log"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$transcriptPath = Join-Path $logDir "keeper_signed_arrival_runtime_latest.txt"
$reportPath = Join-Path $logDir "keeper_signed_arrival_runtime_report.txt"
$rawOut = Join-Path $logDir "$MatchId.stdout.tmp"
$rawErr = Join-Path $logDir "$MatchId.stderr.tmp"
$exe = Join-Path $projectRoot "native\target\release\open_football_standalone.exe"
$transcriptStarted = $false

try {
    Start-Transcript -Path $transcriptPath -Force | Out-Null
    $transcriptStarted = $true
    Write-Host "FC_Sim goalkeeper signed-arrival runtime check"
    Write-Host "Match=$HomeTeam vs $AwayTeam MatchId=$MatchId Seed=$Seed"
    Write-Host "[진행률 0%] 실행 준비"
    if (!(Test-Path -LiteralPath $exe)) { throw "Standalone executable not found: $exe" }
    if ($HomeTeam -eq $AwayTeam) { throw "HomeTeam and AwayTeam must be different." }

    Write-Host "[진행률 20%] 대표 경기 1회 실행"
    $process = Start-Process -FilePath $exe -ArgumentList @($HomeTeam, $AwayTeam, $MatchId, [string]$Seed) -WorkingDirectory $projectRoot -NoNewWindow -PassThru -Wait -RedirectStandardOutput $rawOut -RedirectStandardError $rawErr
    $processExitCode = [int]$process.ExitCode
    Write-Host "[진행률 60%] 경기 종료 - 골키퍼 추적 로그 추출"

    $rows = [System.Collections.Generic.List[object]]::new()
    $summary = [System.Collections.Generic.List[string]]::new()
    $beyondReachEvents = [System.Collections.Generic.List[string]]::new()
    foreach ($sourcePath in @($rawOut, $rawErr)) {
        if (!(Test-Path -LiteralPath $sourcePath)) { continue }
        foreach ($line in [System.IO.File]::ReadLines($sourcePath)) {
            if ($line -match '\[FC_Sim\]\[(StandaloneMatchSummary|StandaloneKeeperSaveDiag)\]') { $summary.Add($line) }
            if ($line -match '\[FC_Sim\]\[KeeperBeyondReach\]') { $beyondReachEvents.Add($line) }
            if ($line -notmatch '\[FC_Sim\]\[KeeperShotTrack\]') { continue }
            $values = @{}
            foreach ($m in [regex]::Matches($line, '([A-Za-z_][A-Za-z0-9_]*)=([^\s]+)')) {
                $values[$m.Groups[1].Value] = $m.Groups[2].Value
            }
            $required = @("shot_key","shot_elapsed","ticks_left","ball_x","ball_y","ball_vx","ball_vy","keeper_x","keeper_y")
            if (@($required | Where-Object { !$values.ContainsKey($_) }).Count -gt 0) { continue }
            $inv = [Globalization.CultureInfo]::InvariantCulture
            $rows.Add([PSCustomObject]@{
                ShotKey = $values["shot_key"]
                Elapsed = [double]::Parse($values["shot_elapsed"], $inv)
                TicksLeft = [double]::Parse($values["ticks_left"], $inv)
                BallX = [double]::Parse($values["ball_x"], $inv)
                BallY = [double]::Parse($values["ball_y"], $inv)
                BallVx = [double]::Parse($values["ball_vx"], $inv)
                BallVy = [double]::Parse($values["ball_vy"], $inv)
                KeeperX = [double]::Parse($values["keeper_x"], $inv)
                KeeperY = [double]::Parse($values["keeper_y"], $inv)
            })
        }
    }

    Write-Host "[진행률 75%] signed ticks_left 전환 여부 분석"
    $report = [System.Collections.Generic.List[string]]::new()
    $report.Add("KEEPER_SIGNED_ARRIVAL_RUNTIME_CHECK")
    $report.Add("Match=$HomeTeam vs $AwayTeam")
    $report.Add("MatchId=$MatchId Seed=$Seed")
    $report.Add("ProcessExitCode=$processExitCode")
    $report.Add("KeeperShotTrackRows=$($rows.Count)")
    $report.Add("KeeperBeyondReachEvents=$($beyondReachEvents.Count)")
    foreach ($line in $summary) { $report.Add($line) }
    foreach ($line in $beyondReachEvents) { $report.Add($line) }

    $groups = @($rows | Group-Object ShotKey)
    $negativeShots = 0
    $negativeRows = 0
    $zeroRows = 0
    $positiveRows = 0
    foreach ($group in $groups) {
        $ordered = @($group.Group | Sort-Object Elapsed)
        $neg = @($ordered | Where-Object { $_.TicksLeft -lt -0.0001 })
        $zero = @($ordered | Where-Object { [math]::Abs($_.TicksLeft) -le 0.0001 })
        $pos = @($ordered | Where-Object { $_.TicksLeft -gt 0.0001 })
        $negativeRows += $neg.Count
        $zeroRows += $zero.Count
        $positiveRows += $pos.Count
        if ($neg.Count -gt 0) {
            $negativeShots++
            $first = $neg[0]
            $last = $ordered[-1]
            $report.Add(("NEGATIVE_SHOT ShotKey={0} FirstNegativeElapsed={1:F3} FirstNegativeTicksLeft={2:F3} Ball=({3:F3},{4:F3}) Velocity=({5:F3},{6:F3}) Keeper=({7:F3},{8:F3}) LastElapsed={9:F3} LastTicksLeft={10:F3} Rows={11}" -f $group.Name,$first.Elapsed,$first.TicksLeft,$first.BallX,$first.BallY,$first.BallVx,$first.BallVy,$first.KeeperX,$first.KeeperY,$last.Elapsed,$last.TicksLeft,$ordered.Count))
        }
    }
    $report.Add("ShotGroups=$($groups.Count)")
    $report.Add("PositiveTicksLeftRows=$positiveRows")
    $report.Add("ZeroTicksLeftRows=$zeroRows")
    $report.Add("NegativeTicksLeftRows=$negativeRows")
    $report.Add("ShotsWithNegativeTicksLeft=$negativeShots")
    if ($processExitCode -ne 0) {
        $report.Add("RESULT=FAIL_MATCH_PROCESS")
    } elseif ($rows.Count -eq 0) {
        $report.Add("RESULT=INCONCLUSIVE_NO_KEEPER_SHOT_TRACK")
    } elseif ($negativeRows -gt 0) {
        $report.Add("RESULT=PASS_SIGNED_ARRIVAL_OBSERVED")
    } else {
        $report.Add("RESULT=INCONCLUSIVE_NO_NEGATIVE_SAMPLE")
    }
    [System.IO.File]::WriteAllLines($reportPath, $report, [System.Text.UTF8Encoding]::new($false))
    Write-Host "[진행률 90%] 요약 보고서 저장"
    Write-Host "Report=$reportPath"
    Write-Host "ShotTrackRows=$($rows.Count) ShotGroups=$($groups.Count) NegativeRows=$negativeRows NegativeShots=$negativeShots"
    $sizeMB = [math]::Round((Get-Item -LiteralPath $reportPath).Length / 1MB, 3)
    Write-Host "ReportSizeMB=$sizeMB"
    if ($sizeMB -ge 10) { throw "Runtime report exceeded 10 MB." }
    if ($processExitCode -ne 0) { throw "Standalone match exited with code $processExitCode." }
    if ($rows.Count -eq 0) { throw "No KeeperShotTrack records were emitted; runtime result is inconclusive." }
    if ($negativeRows -eq 0) { Write-Warning "No negative ticks_left sample in this fixture; do not classify the code fix as runtime-verified." }
    Write-Host "[진행률 100%] 단일 경기 signed-arrival 확인 완료"
    Get-Content -LiteralPath $reportPath
}
finally {
    Remove-Item -LiteralPath $rawOut, $rawErr -Force -ErrorAction SilentlyContinue
    if ($transcriptStarted) { Stop-Transcript | Out-Null }
}
