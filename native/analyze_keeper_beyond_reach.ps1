param(
    [string]$RunDirectory = ""
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $projectRoot "Log"

Write-Host "[진행률 0%] 골키퍼 BeyondReach 기존 로그 분석 초기화"

if ([string]::IsNullOrWhiteSpace($RunDirectory)) {
    $candidates = @(Get-ChildItem -LiteralPath $logRoot -Directory -Filter "local_20_matches_*" |
        Where-Object {
            (Test-Path -LiteralPath (Join-Path $_.FullName "keeper_beyond_reach.csv")) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName "keeper_beyond_reach_linkage.csv")) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName "keeper_shot_track.csv"))
        } | Sort-Object Name -Descending)

    if ($candidates.Count -eq 0) {
        throw "분석 가능한 local_20_matches 로그 폴더를 찾지 못했습니다."
    }
    $RunDirectory = $candidates[0].FullName
}

if (!(Test-Path -LiteralPath $RunDirectory -PathType Container)) {
    throw "분석 폴더가 없습니다: $RunDirectory"
}

$eventPath = Join-Path $RunDirectory "keeper_beyond_reach.csv"
$linkPath = Join-Path $RunDirectory "keeper_beyond_reach_linkage.csv"
$trackPath = Join-Path $RunDirectory "keeper_shot_track.csv"
foreach ($path in @($eventPath, $linkPath, $trackPath)) {
    if (!(Test-Path -LiteralPath $path)) { throw "필수 분석 파일이 없습니다: $path" }
}

Write-Host "[진행률 15%] BeyondReach, linkage, reaction trace CSV 읽는 중"
$events = @(Import-Csv -LiteralPath $eventPath)
$links = @(Import-Csv -LiteralPath $linkPath)
$tracks = @(Import-Csv -LiteralPath $trackPath)

Write-Host "[진행률 30%] 경기·슈터·골키퍼·슈팅 식별자 기준 연결 분석 중"
$details = [System.Collections.Generic.List[object]]::new()
$index = 0
foreach ($event in $events) {
    $index++
    $matchNo = [string]$event.Match
    $tick = [string]$event.Tick
    $shooter = [string]$event.ShooterId
    $keeper = [string]$event.KeeperId
    $shotKey = [string]$event.ShotKey

    $exactTracks = @($tracks | Where-Object {
        [string]$_.Match -eq $matchNo -and
        [string]$_.ShotTick -eq $tick -and
        [string]$_.ShooterId -eq $shooter -and
        [string]$_.KeeperId -eq $keeper -and
        [string]$_.ShotKey -eq $shotKey
    })
    $samePairOtherShots = @($tracks | Where-Object {
        [string]$_.Match -eq $matchNo -and
        [string]$_.ShooterId -eq $shooter -and
        [string]$_.KeeperId -eq $keeper -and
        !([string]$_.ShotTick -eq $tick -and [string]$_.ShotKey -eq $shotKey)
    })

    $link = @($links | Where-Object {
        [string]$_.Match -eq $matchNo -and
        [string]$_.ShotTick -eq $tick -and
        [string]$_.ShooterId -eq $shooter -and
        [string]$_.KeeperId -eq $keeper -and
        [string]$_.ShotKey -eq $shotKey
    } | Select-Object -First 1)

    if ($exactTracks.Count -gt 0) {
        $traceClass = "EXACT_SHOT_TRACE_MATCHED"
    } elseif ($samePairOtherShots.Count -gt 0) {
        $traceClass = "NO_EXACT_TRACE_OTHER_SHOTS_FROM_PAIR_EXIST"
    } else {
        $traceClass = "NO_TRACE_FOR_SHOOTER_KEEPER_PAIR"
    }

    $gap = [double]$event.Gap
    $reach = [double]$event.Reach
    $ratio = if ($reach -gt 0) { [math]::Round($gap / $reach, 3) } else { 0.0 }

    $details.Add([PSCustomObject]@{
        Match = $matchNo
        League = $event.League
        Home = $event.Home
        Away = $event.Away
        Tick = $tick
        ShooterId = $shooter
        KeeperId = $keeper
        ShotKey = $shotKey
        KeeperState = $event.KeeperState
        ShotFate = $event.ShotFate
        ShotXG = $event.ShotXG
        Gap = $gap
        Reach = $reach
        GapReachRatio = $ratio
        LateralError = [double]$event.LateralError
        KeeperGrounded = $event.KeeperGrounded
        Extended = $event.Extended
        ExactTraceRows = $exactTracks.Count
        OtherShotTraceRowsSamePair = $samePairOtherShots.Count
        TraceClass = $traceClass
    })
}

Write-Host "[진행률 55%] 도달 범위, 골키퍼 상태, 슈팅 결과 집계 중"
$gapExceeded = @($details | Where-Object { $_.Gap -gt $_.Reach }).Count
$groundedCount = @($details | Where-Object { [string]$_.KeeperGrounded -eq "True" }).Count
$extendedCount = @($details | Where-Object { [string]$_.Extended -eq "True" }).Count
$exactCount = @($details | Where-Object TraceClass -eq "EXACT_SHOT_TRACE_MATCHED").Count
$otherPairCount = @($details | Where-Object TraceClass -eq "NO_EXACT_TRACE_OTHER_SHOTS_FROM_PAIR_EXIST").Count
$noPairCount = @($details | Where-Object TraceClass -eq "NO_TRACE_FOR_SHOOTER_KEEPER_PAIR").Count

$ratios = @($details | ForEach-Object { [double]$_.GapReachRatio } | Sort-Object)
$ratioAverage = if ($ratios.Count -gt 0) {
    [math]::Round((($ratios | Measure-Object -Average).Average), 3)
} else { 0 }
$ratioMedian = if ($ratios.Count -gt 0) {
    if (($ratios.Count % 2) -eq 1) {
        $ratios[[int][math]::Floor($ratios.Count / 2)]
    } else {
        [math]::Round(($ratios[[int]($ratios.Count / 2) - 1] + $ratios[[int]($ratios.Count / 2)]) / 2, 3)
    }
} else { 0 }

$fateGroups = @($details | Group-Object ShotFate | Sort-Object Name)
$stateGroups = @($details | Group-Object KeeperState | Sort-Object Name)
$traceGroups = @($details | Group-Object TraceClass | Sort-Object Name)

Write-Host "[진행률 75%] 상세 이벤트 보고서 및 요약 저장 중"
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$detailPath = Join-Path $logRoot "keeper_beyond_reach_analysis_$stamp.csv"
$latestDetailPath = Join-Path $logRoot "keeper_beyond_reach_analysis_latest.csv"
$reportPath = Join-Path $logRoot "keeper_beyond_reach_analysis_latest.txt"

$details | Export-Csv -LiteralPath $detailPath -NoTypeInformation -Encoding UTF8
$details | Export-Csv -LiteralPath $latestDetailPath -NoTypeInformation -Encoding UTF8

$report = [System.Collections.Generic.List[string]]::new()
$report.Add("KEEPER_BEYOND_REACH_ANALYSIS")
$report.Add("SourceRunDirectory=$RunDirectory")
$report.Add("BeyondReachEvents=$($details.Count)")
$report.Add("GapGreaterThanReach=$gapExceeded/$($details.Count)")
$report.Add("KeeperGroundedAtEvent=$groundedCount/$($details.Count)")
$report.Add("ExtendedReachEvents=$extendedCount/$($details.Count)")
$report.Add("GapReachRatioAverage=$ratioAverage")
$report.Add("GapReachRatioMedian=$ratioMedian")
$report.Add("")
$report.Add("TRACE_CLASSIFICATION")
foreach ($group in $traceGroups) {
    $report.Add("$($group.Name)=$($group.Count)")
}
$report.Add("")
$report.Add("SHOT_FATE")
foreach ($group in $fateGroups) {
    $report.Add("$($group.Name)=$($group.Count)")
}
$report.Add("")
$report.Add("KEEPER_STATE")
foreach ($group in $stateGroups) {
    $report.Add("$($group.Name)=$($group.Count)")
}
$report.Add("")
$report.Add("INTERPRETATION")
$report.Add("GapGreaterThanReach means the measured keeper-to-ball gap exceeded the calculated reach at the BeyondReach decision; it is not, by itself, proof of an AI defect.")
$report.Add("A missing exact KeeperShotTrack row is classified separately from a missing trace for the entire shooter-keeper pair.")
$report.Add("KeeperBeyondReach already contains shot identity, keeper state, coordinates, gap, reach and lateral error; the event remains self-contained when optional reaction traces are absent.")
$report.Add("")
$report.Add("DETAIL_CSV=$latestDetailPath")
$report | Set-Content -LiteralPath $reportPath -Encoding UTF8

Write-Host "[진행률 90%] 결과 파일 크기와 이벤트 수 확인 중"
$reportBytes = (Get-Item -LiteralPath $reportPath).Length
$detailBytes = (Get-Item -LiteralPath $latestDetailPath).Length
if ($reportBytes -gt 10MB -or $detailBytes -gt 10MB) {
    throw "분석 결과 파일이 10MB 제한을 초과했습니다."
}
if ($details.Count -ne $events.Count) {
    throw "분석 이벤트 수가 원본 BeyondReach 행 수와 일치하지 않습니다."
}

Write-Host "SourceRun=$RunDirectory"
Write-Host "BeyondReach=$($details.Count) ExactTrace=$exactCount OtherShotPair=$otherPairCount NoPairTrace=$noPairCount"
Write-Host "GapGreaterThanReach=$gapExceeded Grounded=$groundedCount Extended=$extendedCount"
Write-Host "Report=$reportPath"
Write-Host "Detail=$latestDetailPath"
Write-Host "ReportSizeBytes=$reportBytes DetailSizeBytes=$detailBytes"
Write-Host "[진행률 100%] 골키퍼 BeyondReach 기존 로그 분석 완료"
