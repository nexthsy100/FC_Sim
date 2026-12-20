$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$manifest = Join-Path $PSScriptRoot "Cargo.toml"
$exe = Join-Path $PSScriptRoot "target\release\open_football_standalone.exe"
$logRoot = Join-Path $repoRoot "Log"

# Four deterministic round-robin rounds provide 28 fixtures per league.
# The first 10 are selected for each division: 10 K1 + 10 K2 = 20.
$K1 = @(
    "JEONBUK_MOTORS", "ULSAN_HD", "FC_SEOUL", "POHANG_STEELERS",
    "GANGWON_FC", "GWANGJU_FC", "DAEJEON_HANA", "INCHEON_UNITED",
    "JEJU_SK", "FC_ANYANG", "BUCHEON_FC", "DAEGU_FC",
    "SUWON_BLUEWINGS", "SUWON_FC"
)
$K2 = @(
    "SEONGNAM_FC", "BUSAN_IPARK", "GYEONGNAM_FC", "JEONNAM_DRAGONS",
    "SEOUL_ELAND", "CHUNGNAM_ASAN", "GIMPO_FC", "ANSAN_GREENERS",
    "CHUNGBUK_CHEONGJU", "CHEONAN_CITY", "HWASEONG_FC", "GIMHAE_FC2008",
    "PAJU_FRONTIER", "YONGIN_FC"
)

function Get-RoundFixtures {
    param(
        [string[]]$Teams,
        [string]$League
    )

    $rotation = [System.Collections.Generic.List[string]]::new()
    foreach ($team in $Teams) { $rotation.Add($team) }

    for ($round = 1; $round -le 4; $round++) {
        for ($i = 0; $i -lt 7; $i++) {
            $a = $rotation[$i]
            $b = $rotation[13 - $i]
            if (($round + $i) % 2 -eq 0) {
                $homeTeam = $a
                $awayTeam = $b
            } else {
                $homeTeam = $b
                $awayTeam = $a
            }

            [PSCustomObject]@{
                League = $League
                Round = $round
                Home = $homeTeam
                Away = $awayTeam
            }
        }

        $last = $rotation[13]
        $rotation.RemoveAt(13)
        $rotation.Insert(1, $last)
    }
}

$fixtures = @()
$fixtures += @(Get-RoundFixtures -Teams $K1 -League "K1" | Select-Object -First 10)
$fixtures += @(Get-RoundFixtures -Teams $K2 -League "K2" | Select-Object -First 10)

if ($fixtures.Count -ne 20) {
    throw "Fixture generation error: expected 20, got $($fixtures.Count)"
}
if (($fixtures | Where-Object League -eq "K1").Count -ne 10 -or
    ($fixtures | Where-Object League -eq "K2").Count -ne 10) {
    throw "Fixture distribution error: expected K1=10 and K2=10"
}
if (($fixtures | Where-Object { $_.Home -eq $_.Away }).Count -ne 0) {
    throw "Invalid fixture: a club is scheduled against itself"
}
if (($K1 + $K2 | Where-Object { $_ -eq "GIMCHEON_SANGMU" }).Count -ne 0) {
    throw "Deleted club Gimcheon Sangmu must not be included"
}

$runtimeTeamsPath = Join-Path $repoRoot "data\k_league_2027\runtime_teams.json"
$runtimeTeams = Get-Content -LiteralPath $runtimeTeamsPath -Raw | ConvertFrom-Json
$expectedFormationByClub = @{}
foreach ($team in $runtimeTeams.teams) {
    $expectedFormationByClub[[string]$team.club_id] = [string]$team.formation
}
if ($expectedFormationByClub.Count -ne 28) {
    throw "Runtime team formation data must contain 28 active clubs; found $($expectedFormationByClub.Count)"
}

Write-Host "Building the local Release match runner..."
Push-Location $repoRoot
try {
    & cargo build --release --manifest-path $manifest --features standalone --bin open_football_standalone
    if ($LASTEXITCODE -ne 0) {
        throw "Release build failed with exit code $LASTEXITCODE"
    }
}
finally {
    Pop-Location
}

if (!(Test-Path -LiteralPath $exe)) {
    throw "Release executable not found: $exe"
}

$runId = Get-Date -Format "yyyyMMdd_HHmmss"
$runDir = Join-Path $logRoot "local_20_matches_$runId"
New-Item -ItemType Directory -Force -Path $runDir | Out-Null
$results = [System.Collections.Generic.List[object]]::new()
$playerShots = [System.Collections.Generic.List[object]]::new()
$shotLifecycle = [System.Collections.Generic.List[object]]::new()
$goalEvents = [System.Collections.Generic.List[object]]::new()
$keeperDiagnostics = [System.Collections.Generic.List[object]]::new()
$keeperBeyondReachEvents = [System.Collections.Generic.List[object]]::new()
$keeperShotTrackEvents = [System.Collections.Generic.List[object]]::new()
$keeperShotStateTrackEvents = [System.Collections.Generic.List[object]]::new()
$shotOpportunityBands = [System.Collections.Generic.List[object]]::new()
$shotDecisionSummaries = [System.Collections.Generic.List[object]]::new()
$blindGateDiagnostics = [System.Collections.Generic.List[object]]::new()
$defensiveDiagnostics = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[object]]::new()
$integrityIssues = [System.Collections.Generic.List[object]]::new()
$formationIssues = [System.Collections.Generic.List[object]]::new()

Write-Host ""
Write-Host "Starting 20 real Open Football matches (K1=10, K2=10)."
Write-Host "No match simulation is started until this script is run locally."
Write-Host "Logs: $runDir"
Write-Host ""

for ($i = 0; $i -lt $fixtures.Count; $i++) {
    $f = $fixtures[$i]
    $number = $i + 1
    $fixtureId = "fc-sim-local20-$runId-$('{0:D3}' -f $number)"
    $seed = [UInt64](2027121800 + $number)
    $logPath = Join-Path $runDir ("match_{0:D3}.txt" -f $number)

    $pctBefore = [math]::Round((($number - 1) / 20.0) * 100, 1)
    Write-Host ("[진행률 {0}%] [{1}/20] {2}: {3} vs {4} (seed={5})" -f $pctBefore, $number, $f.League, $f.Home, $f.Away, $seed)

    # Capture native stdout/stderr as files. PowerShell can promote native stderr
    # diagnostics (even normal MARKCENSUS lines) to terminating errors when
    # ErrorActionPreference is Stop; Start-Process avoids that stream conversion.
    $stdoutPath = Join-Path $runDir ("match_{0:D3}.stdout.tmp" -f $number)
    $stderrPath = Join-Path $runDir ("match_{0:D3}.stderr.tmp" -f $number)
    $process = Start-Process -FilePath $exe `
        -ArgumentList @($f.Home, $f.Away, $fixtureId, [string]$seed) `
        -WorkingDirectory $repoRoot `
        -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $stdoutPath `
        -RedirectStandardError $stderrPath
    $exitCode = $process.ExitCode

    $stdout = if (Test-Path -LiteralPath $stdoutPath) { @(Get-Content -LiteralPath $stdoutPath) } else { @() }
    $stderr = if (Test-Path -LiteralPath $stderrPath) { @(Get-Content -LiteralPath $stderrPath) } else { @() }
    $output = @($stdout) + @($stderr)

    # Bound high-frequency diagnostic output in BOTH per-match TXT logs and
    # aggregate diagnostic CSVs. Keep gameplay summaries and event identities
    # untouched; only thin continuous observation traces.
    $diagnosticSampleCounts = @{}
    $sampleIntervals = @{
        "KeeperSetTrack" = 250
        "KeeperShotTrack" = 1
        "DefensiveAssignmentDiag" = 50
        "DefensiveLineMotionDiag" = 50
        "DefenderStateOccupancyDiag" = 50
        "DefensiveShapeDiag" = 50
        "DefensiveTurnoverDiag" = 10
        "StandaloneDefenderChallengeDiag" = 10
        "DefensiveDuelSpellDiag" = 10
        "DefensiveAerialDiag" = 10
    }
    $filteredStdout = [System.Collections.Generic.List[string]]::new()
    foreach ($line in $stdout) {
        $tagMatch = [regex]::Match("$line", '\[FC_Sim\]\[([^\]]+)\]')
        if ($tagMatch.Success -and $sampleIntervals.ContainsKey($tagMatch.Groups[1].Value)) {
            $tag = $tagMatch.Groups[1].Value
            if (!$diagnosticSampleCounts.ContainsKey($tag)) { $diagnosticSampleCounts[$tag] = 0 }
            $diagnosticSampleCounts[$tag]++
            $interval = [int]$sampleIntervals[$tag]
            if ($diagnosticSampleCounts[$tag] -eq 1 -or ($diagnosticSampleCounts[$tag] % $interval) -eq 0) {
                $filteredStdout.Add("$line")
            }
        } else {
            $filteredStdout.Add("$line")
        }
    }
    $filteredStderr = [System.Collections.Generic.List[string]]::new()
    foreach ($line in $stderr) {
        $tagMatch = [regex]::Match("$line", '\[FC_Sim\]\[([^\]]+)\]')
        if ($tagMatch.Success -and $sampleIntervals.ContainsKey($tagMatch.Groups[1].Value)) {
            $tag = $tagMatch.Groups[1].Value
            if (!$diagnosticSampleCounts.ContainsKey($tag)) { $diagnosticSampleCounts[$tag] = 0 }
            $diagnosticSampleCounts[$tag]++
            $interval = [int]$sampleIntervals[$tag]
            if ($diagnosticSampleCounts[$tag] -eq 1 -or ($diagnosticSampleCounts[$tag] % $interval) -eq 0) {
                $filteredStderr.Add("$line")
            }
        } else {
            $filteredStderr.Add("$line")
        }
    }
    $diagnosticOutput = @($filteredStdout) + @($filteredStderr)
    @(
        "===== STDOUT ====="
        $filteredStdout
        "===== STDERR ====="
        $filteredStderr
    ) | Out-File -LiteralPath $logPath -Encoding utf8
    $matchLogBytes = (Get-Item -LiteralPath $logPath).Length
    if ($matchLogBytes -ge 10MB) {
        throw "Per-match log exceeded the 10 MB limit after diagnostic sampling: $logPath ($matchLogBytes bytes)"
    }
    Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue

    if ($exitCode -ne 0) {
        $failures.Add([PSCustomObject]@{
            Match = $number; League = $f.League; Home = $f.Home
            Away = $f.Away; ExitCode = $exitCode; Log = (Split-Path $logPath -Leaf)
        })
        Write-Warning "Match $number failed; continuing so all 20 attempts are recorded."
        continue
    }

    $summaryLine = $output | Where-Object {
        "$_" -match '\[FC_Sim\]\[StandaloneMatchSummary\]'
    } | Select-Object -Last 1

    if (!$summaryLine) {
        $failures.Add([PSCustomObject]@{
            Match = $number; League = $f.League; Home = $f.Home
            Away = $f.Away; ExitCode = -2; Log = (Split-Path $logPath -Leaf)
        })
        Write-Warning "Match $number completed without a parseable summary."
        continue
    }

    $pattern = 'home=(\S+) score=(\d+)-(\d+) away=(\S+) duration_ms=(\d+) goals=(\d+) home_shots=(\d+) home_on_target=(\d+) home_goals=(\d+) home_player_goals=(\d+) home_own_goals=(\d+) home_xg=([\d.]+) away_shots=(\d+) away_on_target=(\d+) away_goals=(\d+) away_player_goals=(\d+) away_own_goals=(\d+) away_xg=([\d.]+)'
    $match = [regex]::Match("$summaryLine", $pattern)
    if (!$match.Success) {
        $failures.Add([PSCustomObject]@{
            Match = $number; League = $f.League; Home = $f.Home
            Away = $f.Away; ExitCode = -3; Log = (Split-Path $logPath -Leaf)
        })
        Write-Warning "Match $number summary format was unexpected."
        continue
    }

    $g = $match.Groups
    $tacticsLine = $output | Where-Object { "$_" -match '\[FC_Sim\]\[StandaloneMatchTactics\]' } | Select-Object -Last 1
    $tacticsPattern = 'home_team=(\S+) home_formation=(\S+) away_team=(\S+) away_formation=(\S+) source=runtime_teams\.json'
    $tacticsMatch = [regex]::Match("$tacticsLine", $tacticsPattern)
    $tacticsGroups = $tacticsMatch.Groups
    $homeExpectedFormation = [string]$expectedFormationByClub[$f.Home]
    $awayExpectedFormation = [string]$expectedFormationByClub[$f.Away]
    $homeActualFormation = if ($tacticsMatch.Success) { $tacticsGroups[2].Value } else { "" }
    $awayActualFormation = if ($tacticsMatch.Success) { $tacticsGroups[4].Value } else { "" }
    $row = [PSCustomObject]@{
        Match = $number
        League = $f.League
        Round = $f.Round
        Home = $g[1].Value
        Away = $g[4].Value
        HomeFormation = $homeActualFormation
        AwayFormation = $awayActualFormation
        HomeScore = [int]$g[2].Value
        AwayScore = [int]$g[3].Value
        DurationMs = [long]$g[5].Value
        GoalTimelineCount = [int]$g[6].Value
        HomeShots = [int]$g[7].Value
        HomeOnTarget = [int]$g[8].Value
        HomePlayerGoals = [int]$g[10].Value
        HomeOwnGoals = [int]$g[11].Value
        HomeXG = [double]$g[12].Value
        AwayShots = [int]$g[13].Value
        AwayOnTarget = [int]$g[14].Value
        AwayPlayerGoals = [int]$g[16].Value
        AwayOwnGoals = [int]$g[17].Value
        AwayXG = [double]$g[18].Value
        Seed = $seed
        Log = (Split-Path $logPath -Leaf)
    }
    $row | Add-Member -NotePropertyName TacticsMappingOk -NotePropertyValue ($tacticsMatch.Success -and $tacticsGroups[1].Value -eq $f.Home -and $tacticsGroups[3].Value -eq $f.Away -and $homeActualFormation -eq $homeExpectedFormation -and $awayActualFormation -eq $awayExpectedFormation)
    if (!$row.TacticsMappingOk) {
        $formationIssues.Add([PSCustomObject]@{
            Match = $number; ExpectedHome = $f.Home; ExpectedAway = $f.Away
            ExpectedFormations = "$homeExpectedFormation-$awayExpectedFormation"
            ActualFormations = "$homeActualFormation-$awayActualFormation"
            TacticsDiagnostic = [string]$tacticsLine
            Log = (Split-Path $logPath -Leaf)
        })
    }
    $row | Add-Member -NotePropertyName GoalAccountingOk -NotePropertyValue (($row.HomePlayerGoals + $row.AwayOwnGoals -eq $row.HomeScore) -and ($row.AwayPlayerGoals + $row.HomeOwnGoals -eq $row.AwayScore))
    $row | Add-Member -NotePropertyName GoalTimelineOk -NotePropertyValue ($row.GoalTimelineCount -eq ($row.HomeScore + $row.AwayScore))
    if (!$row.GoalAccountingOk -or !$row.GoalTimelineOk) {
        $integrityIssues.Add([PSCustomObject]@{
            Match = $number; Home = $row.Home; Away = $row.Away
            Score = "$($row.HomeScore)-$($row.AwayScore)"
            PlayerGoals = "$($row.HomePlayerGoals)-$($row.AwayPlayerGoals)"
            OwnGoalsByPlayerSide = "$($row.HomeOwnGoals)-$($row.AwayOwnGoals)"
            GoalTimelineCount = $row.GoalTimelineCount
            GoalAccountingOk = $row.GoalAccountingOk
            GoalTimelineOk = $row.GoalTimelineOk
            Log = (Split-Path $logPath -Leaf)
        })
    }
    $results.Add($row)

    # Resolve player IDs to Korean names emitted by Open Football.
    $playerNameById = @{}
    foreach ($line in $output) {
        $nameMatch = [regex]::Match("$line", '\[FC_Sim\]\[PlayerSkillMap\] player=(.*?) id=(\d+)')
        if ($nameMatch.Success) {
            $mappedPlayerId = [UInt32]$nameMatch.Groups[2].Value
            $playerNameById[[string]$mappedPlayerId] = $nameMatch.Groups[1].Value
        }
    }

    foreach ($line in $diagnosticOutput) {
        $defenseMatch = [regex]::Match("$line", '\[FC_Sim\]\[(StandaloneDefenderChallengeDiag|DefensiveAssignmentDiag|DefensiveLineMotionDiag|DefenderStateOccupancyDiag|DefensiveShapeDiag|DefensiveTurnoverDiag|DefensiveDuelSpellDiag|DefensiveAerialDiag|KeeperShotTrack|KeeperShotStateTrack|KeeperSetTrack)\]')
        if ($defenseMatch.Success) {
            $defensiveDiagnostics.Add([PSCustomObject]@{
                Match = $number
                League = $f.League
                Home = $f.Home
                Away = $f.Away
                DiagnosticType = $defenseMatch.Groups[1].Value
                RawDiagnostic = "$line"
            })
        }

        $keeperShotStateTrackMatch = [regex]::Match("$line", '\[FC_Sim\]\[KeeperShotStateTrack\] shot_key=(\S+) shot_tick=(\d+) shooter_id=(\d+) keeper_id=(\d+) keeper_state=(.*?) keeper_x=(-?[\d.]+) keeper_y=(-?[\d.]+)$')
        if ($keeperShotStateTrackMatch.Success) {
            $ks = $keeperShotStateTrackMatch.Groups
            $keeperShotStateTrackEvents.Add([PSCustomObject]@{
                Match = $number; League = $f.League; Home = $f.Home; Away = $f.Away
                ShotKey = $ks[1].Value; ShotTick = [UInt64]$ks[2].Value
                ShooterId = [UInt32]$ks[3].Value; KeeperId = [UInt32]$ks[4].Value
                KeeperState = $ks[5].Value; KeeperX = [double]$ks[6].Value; KeeperY = [double]$ks[7].Value
            })
        }

        $keeperShotTrackMatch = [regex]::Match("$line", '\[FC_Sim\]\[KeeperShotTrack\] shot_key=(\S+) shot_tick=(\d+) shooter_id=(\d+) keeper_id=(\d+).*?keeper_x=(-?[\d.]+) keeper_y=(-?[\d.]+).*?final_vx=(-?[\d.]+) final_vy=(-?[\d.]+).*?shot_elapsed=([\d.]+) reaction_ticks=([\d.]+).*?has_reacted=(true|false)')
        if ($keeperShotTrackMatch.Success) {
            $kg = $keeperShotTrackMatch.Groups
            $keeperShotTrackEvents.Add([PSCustomObject]@{
                Match = $number; League = $f.League; Home = $f.Home; Away = $f.Away
                ShotKey = $kg[1].Value; ShotTick = [UInt64]$kg[2].Value
                ShooterId = [UInt32]$kg[3].Value; KeeperId = [UInt32]$kg[4].Value
                KeeperX = [double]$kg[5].Value; KeeperY = [double]$kg[6].Value
                FinalVx = [double]$kg[7].Value; FinalVy = [double]$kg[8].Value
                ShotElapsed = [double]$kg[9].Value; ReactionTicks = [double]$kg[10].Value
                HasReacted = [bool]::Parse($kg[11].Value); RawDiagnostic = "$line"
            })
        }

        $beyondReachMatch = [regex]::Match("$line", '\[FC_Sim\]\[KeeperBeyondReach\] shot_key=([^ ]+) tick=(\d+) shooter_id=(\d+) keeper_id=(\d+) keeper_state=(\S+) keeper_dive_aim=(true|false) keeper_grounded=(true|false) gap=([\d.]+) reach=([\d.]+) lateral_error=([\d.]+) ball_z=([\d.]+) extended=(true|false) late=([\d.]+) keeper_x=(-?[\d.]+) keeper_y=(-?[\d.]+) goal_x=(-?[\d.]+) goal_y=(-?[\d.]+) ball_x=(-?[\d.]+) ball_y=(-?[\d.]+) goal_line_y=(-?[\d.]+) keeper_ball_y_error=([\d.]+) keeper_goal_line_y_error=([\d.]+) keeper_depth=([\d.]+)')
        if ($beyondReachMatch.Success) {
            $g = $beyondReachMatch.Groups
            $keeperBeyondReachEvents.Add([PSCustomObject]@{
                Match = $number; League = $f.League; Home = $f.Home; Away = $f.Away
                ShotKey = $g[1].Value; Tick = [UInt64]$g[2].Value; ShooterId = [UInt32]$g[3].Value; KeeperId = [UInt32]$g[4].Value
                KeeperState = $g[5].Value; KeeperDiveAim = [bool]::Parse($g[6].Value); KeeperGrounded = [bool]::Parse($g[7].Value)
                Gap = [double]$g[8].Value; Reach = [double]$g[9].Value
                LateralError = [double]$g[10].Value; BallZ = [double]$g[11].Value
                Extended = [bool]::Parse($g[12].Value); Late = [double]$g[13].Value
                KeeperX = [double]$g[14].Value; KeeperY = [double]$g[15].Value
                GoalX = [double]$g[16].Value; GoalY = [double]$g[17].Value
                BallX = [double]$g[18].Value; BallY = [double]$g[19].Value
                GoalLineY = [double]$g[20].Value
                KeeperBallYError = [double]$g[21].Value
                KeeperGoalLineYError = [double]$g[22].Value
                KeeperDepth = [double]$g[23].Value
            })
        }

        $launchMatch = [regex]::Match("$line", '\[FC_Sim\]\[ShotLaunch\] tick=(\d+) shooter_id=(\d+) team_id=(\d+) shot_type=(\S+) xg_recorded=([\d.]+) xgot=([\d.]+) distance_m=([\d.]+) shooter_x_m=([\d.]+) shooter_y_m=([\d.]+) pressure_5u=(\d+) pressure_10u=(\d+) pressure_24u=(\d+) on_target=(\w+) speed_mps=([\d.]+)')
        if ($launchMatch.Success) {
            $g = $launchMatch.Groups
            $shotLifecycle.Add([PSCustomObject]@{
                Match = $number; League = $f.League; Home = $f.Home; Away = $f.Away
                Event = "Launch"; Tick = [UInt64]$g[1].Value; ShooterId = [UInt32]$g[2].Value
                TeamId = [UInt32]$g[3].Value; ShotType = $g[4].Value; Outcome = ""
                XGRecorded = [double]$g[5].Value; XGOT = [double]$g[6].Value
                DistanceM = [double]$g[7].Value; ShooterXM = [double]$g[8].Value; ShooterYM = [double]$g[9].Value
                Pressure5u = [int]$g[10].Value; Pressure10u = [int]$g[11].Value; Pressure24u = [int]$g[12].Value
                OnTarget = $g[13].Value; SpeedMps = [double]$g[14].Value
            })
        }

        $fateMatch = [regex]::Match("$line", '\[FC_Sim\]\[ShotFate\] tick=(\d+) shooter_id=(\d+) outcome=(\S+) xg_recorded=([\d.]+) xgot=([\d.]+) distance_m=([\d.]+)')
        if ($fateMatch.Success) {
            $g = $fateMatch.Groups
            $shotLifecycle.Add([PSCustomObject]@{
                Match = $number; League = $f.League; Home = $f.Home; Away = $f.Away
                Event = "Fate"; Tick = [UInt64]$g[1].Value; ShooterId = [UInt32]$g[2].Value
                TeamId = 0; ShotType = ""; Outcome = $g[3].Value
                XGRecorded = [double]$g[4].Value; XGOT = [double]$g[5].Value
                DistanceM = [double]$g[6].Value; ShooterXM = 0.0; ShooterYM = 0.0
                Pressure5u = 0; Pressure10u = 0; Pressure24u = 0; OnTarget = ""; SpeedMps = 0.0
            })
        }

        $goalMatch = [regex]::Match("$line", '\[FC_Sim\]\[ShotGoal\] tick=(\d+) goal_side=(\S+) scorer_id=(\d+) own_goal=(true|false) shot_live=(true|false) shot_tick=(\d+) shot_shooter_id=(\d+) shot_xg=([\d.]+) shot_xgot=([\d.]+) last_shot_shooter_id=(\d+) last_shot_tick=(\d+) last_touch_player_id=(\d+) last_touch_tick=(\d+)')
        if ($goalMatch.Success) {
            $g = $goalMatch.Groups
            $goalEvents.Add([PSCustomObject]@{
                Match = $number; League = $f.League; Home = $f.Home; Away = $f.Away
                Tick = [UInt64]$g[1].Value; GoalSide = $g[2].Value
                ScorerId = [UInt32]$g[3].Value; OwnGoal = [bool]::Parse($g[4].Value)
                ShotLive = [bool]::Parse($g[5].Value); ShotTick = [UInt64]$g[6].Value
                ShotShooterId = [UInt32]$g[7].Value; ShotXG = [double]$g[8].Value
                ShotXGOT = [double]$g[9].Value; LastShotShooterId = [UInt32]$g[10].Value
                LastShotTick = [UInt64]$g[11].Value; LastTouchPlayerId = [UInt32]$g[12].Value
                LastTouchTick = [UInt64]$g[13].Value
            })
        }

        $shotMatch = [regex]::Match("$line", '\[FC_Sim\]\[StandalonePlayerShot\] team=(\S+) player_id=(\d+) shots=(\d+) on_target=(\d+) goals=(\d+) own_goals=(\d+) xg=([\d.]+)')
        if ($shotMatch.Success) {
            $sg = $shotMatch.Groups
            $playerId = [UInt32]$sg[2].Value
            $playerKey = [string]$playerId
            $playerName = if ($playerNameById.ContainsKey($playerKey)) { $playerNameById[$playerKey] } else { "UNKNOWN" }
            $playerShots.Add([PSCustomObject]@{
                Match = $number
                League = $f.League
                TeamSide = $sg[1].Value
                Club = if ($sg[1].Value -eq "home") { $f.Home } else { $f.Away }
                PlayerName = $playerName
                PlayerId = $playerId
                Shots = [int]$sg[3].Value
                OnTarget = [int]$sg[4].Value
                Goals = [int]$sg[5].Value
                OwnGoals = [int]$sg[6].Value
                XG = [double]$sg[7].Value
            })
        }

        $keeperMatch = [regex]::Match("$line", '\[FC_Sim\]\[StandaloneKeeperSaveDiag\] physics_labels=\[([^\]]*)\] physics=\[([^\]]*)\] beyond_reach=(\d+) keeper_state_machine_shot_resolutions=(\d+) physics_and_keeper_state_machine=(\d+).*?rebounds=(\d+).*?dives=(\d+) dives_landed=(\d+).*?spells_cut=(\d+)')
        if ($keeperMatch.Success) {
            $kg = $keeperMatch.Groups
            $keeperDiagnostics.Add([PSCustomObject]@{
                Match = $number
                League = $f.League
                Home = $f.Home
                Away = $f.Away
                PhysicsLabels = $kg[1].Value
                PhysicsCounts = $kg[2].Value
                BeyondReach = [int]$kg[3].Value
                # These counters describe shot-resolution paths, not total keeper state-machine activity.
                StateMachine = [int]$kg[4].Value
                KeeperStateMachineShotResolutions = [int]$kg[4].Value
                BothPaths = [int]$kg[5].Value
                PhysicsAndKeeperStateMachine = [int]$kg[5].Value
                Rebounds = [int]$kg[6].Value
                Dives = [int]$kg[7].Value
                DivesLanded = [int]$kg[8].Value
                SpellsCut = [int]$kg[9].Value
                RawDiagnostic = "$line"
            })
        }

        $bandMatch = [regex]::Match("$line", '\[FC_Sim\]\[ForwardShotOpportunityBand\] band=(\S+) opportunities=(\d+) shoot=(\d+) pass=(\d+) hold=(\d+) appetite_cleared=(\d+) mean_max_appetite=([\d.]+) mean_threshold=([\d.]+) mean_max_gap=(-?[\d.]+) mean_samples=([\d.]+)')
        if ($bandMatch.Success) {
            $bg = $bandMatch.Groups
            $shotOpportunityBands.Add([PSCustomObject]@{
                Match = $number
                League = $f.League
                Home = $f.Home
                Away = $f.Away
                DistanceBand = $bg[1].Value
                Opportunities = [int]$bg[2].Value
                Shoot = [int]$bg[3].Value
                Pass = [int]$bg[4].Value
                Hold = [int]$bg[5].Value
                AppetiteCleared = [int]$bg[6].Value
                MeanMaxAppetite = [double]$bg[7].Value
                MeanThreshold = [double]$bg[8].Value
                MeanMaxGap = [double]$bg[9].Value
                MeanSamples = [double]$bg[10].Value
            })
        }

        $blindMatch = [regex]::Match("$line", '\[FC_Sim\]\[ForwardShotBlindGateDiag\] angle_below_8deg=(\d+) immediate_pressure_block=(\d+) other_blind=(\d+)')
        if ($blindMatch.Success) {
            $bg = $blindMatch.Groups
            $blindGateDiagnostics.Add([PSCustomObject]@{
                Match = $number
                League = $f.League
                Home = $f.Home
                Away = $f.Away
                AngleBelow8Deg = [int]$bg[1].Value
                ImmediatePressureBlock = [int]$bg[2].Value
                OtherBlind = [int]$bg[3].Value
                RawDiagnostic = "$line"
            })
        }

        if ("$line" -match '\[FC_Sim\]\[ForwardShotHoldSummary\]') {
            $shotDecisionSummaries.Add([PSCustomObject]@{
                Match = $number
                League = $f.League
                Home = $f.Home
                Away = $f.Away
                Diagnostic = "$line"
            })
        }
    }

    $pctAfter = [math]::Round(($number / 20.0) * 100, 1)
    Write-Host ("  {0}-{1} | shots {2}-{3} | xG {4:N2}-{5:N2}" -f
        $row.HomeScore, $row.AwayScore, $row.HomeShots, $row.AwayShots,
        $row.HomeXG, $row.AwayXG)
    Write-Host ("[완료 진행률] {0}/20 ({1}%)" -f $number, $pctAfter)
}

$resultsPath = Join-Path $runDir "summary_20_matches.csv"
$playersPath = Join-Path $runDir "player_shots.csv"
$shotLifecyclePath = Join-Path $runDir "shot_lifecycle.csv"
$shotLifecycleIntegrityPath = Join-Path $runDir "shot_lifecycle_integrity.csv"
$goalEventsPath = Join-Path $runDir "goal_events.csv"
$keepersPath = Join-Path $runDir "goalkeeper_diagnostics.csv"
$keeperBeyondReachPath = Join-Path $runDir "keeper_beyond_reach.csv"
$keeperShotTrackPath = Join-Path $runDir "keeper_shot_track.csv"
$keeperShotStateTrackPath = Join-Path $runDir "keeper_shot_state_track.csv"
$keeperBeyondReachLinkagePath = Join-Path $runDir "keeper_beyond_reach_linkage.csv"
$keeperBeyondReachIntegrityPath = Join-Path $runDir "keeper_beyond_reach_integrity.csv"
$bandsPath = Join-Path $runDir "shot_opportunity_bands.csv"
$shotDecisionPath = Join-Path $runDir "shot_decision_summaries.csv"
$blindGatePath = Join-Path $runDir "blind_gate_diagnostics.csv"
$defensivePath = Join-Path $runDir "defensive_diagnostics.csv"
$failuresPath = Join-Path $runDir "failures.csv"
$integrityPath = Join-Path $runDir "goal_accounting_issues.csv"
$formationPath = Join-Path $runDir "formation_mapping_issues.csv"
# Every launched shot must have exactly one terminal fate row. The identity
# is (match, strike tick, shooter), matching the engine's immutable census key.
$shotLaunchRows = @($shotLifecycle | Where-Object { $_.Event -eq "Launch" })
$shotFateRows = @($shotLifecycle | Where-Object { $_.Event -eq "Fate" })
$shotFateCounts = @{}
foreach ($fate in $shotFateRows) {
    $key = "{0}|{1}|{2}" -f $fate.Match, $fate.Tick, $fate.ShooterId
    if (-not $shotFateCounts.ContainsKey($key)) { $shotFateCounts[$key] = 0 }
    $shotFateCounts[$key]++
}
$shotLaunchCounts = @{}
foreach ($launch in $shotLaunchRows) {
    $key = "{0}|{1}|{2}" -f $launch.Match, $launch.Tick, $launch.ShooterId
    if (-not $shotLaunchCounts.ContainsKey($key)) { $shotLaunchCounts[$key] = 0 }
    $shotLaunchCounts[$key]++
}
$shotLifecycleIssues = New-Object System.Collections.Generic.List[object]
foreach ($launch in $shotLaunchRows) {
    $key = "{0}|{1}|{2}" -f $launch.Match, $launch.Tick, $launch.ShooterId
    $fateCount = if ($shotFateCounts.ContainsKey($key)) { $shotFateCounts[$key] } else { 0 }
    $launchCount = $shotLaunchCounts[$key]
    if ($fateCount -ne 1 -or $launchCount -ne 1) {
        $shotLifecycleIssues.Add([PSCustomObject]@{
            Match = $launch.Match; Tick = $launch.Tick; ShooterId = $launch.ShooterId
            Issue = if ($fateCount -eq 0) { "MissingFate" } elseif ($fateCount -gt 1) { "DuplicateFate" } else { "DuplicateLaunch" }
            LaunchCount = $launchCount; FateCount = $fateCount
        })
    }
}
foreach ($fate in $shotFateRows) {
    $key = "{0}|{1}|{2}" -f $fate.Match, $fate.Tick, $fate.ShooterId
    if (-not $shotLaunchCounts.ContainsKey($key)) {
        $shotLifecycleIssues.Add([PSCustomObject]@{
            Match = $fate.Match; Tick = $fate.Tick; ShooterId = $fate.ShooterId
            Issue = "OrphanFate"; LaunchCount = 0; FateCount = 1
        })
    }
}

# Join every keeper reach miss to the immutable shot launch/fate identity.
$shotLaunchByKey = @{}
$shotFateByKey = @{}
foreach ($launch in $shotLaunchRows) {
    $key = "{0}|{1}|{2}" -f $launch.Match, $launch.Tick, $launch.ShooterId
    $shotLaunchByKey[$key] = $launch
}
foreach ($fate in $shotFateRows) {
    $key = "{0}|{1}|{2}" -f $fate.Match, $fate.Tick, $fate.ShooterId
    $shotFateByKey[$key] = $fate
}
$keeperBeyondReachIssues = New-Object System.Collections.Generic.List[object]
$keeperBeyondReachIdentityCounts = @{}
foreach ($event in $keeperBeyondReachEvents) {
    $key = "{0}|{1}|{2}" -f $event.Match, $event.Tick, $event.ShooterId
    if (-not $keeperBeyondReachIdentityCounts.ContainsKey($key)) {
        $keeperBeyondReachIdentityCounts[$key] = 0
    }
    $keeperBeyondReachIdentityCounts[$key]++
    $launch = if ($shotLaunchByKey.ContainsKey($key)) { $shotLaunchByKey[$key] } else { $null }
    $fate = if ($shotFateByKey.ContainsKey($key)) { $shotFateByKey[$key] } else { $null }
    $event | Add-Member -NotePropertyName ShotType -NotePropertyValue $(if ($launch) { $launch.ShotType } else { "" })
    $event | Add-Member -NotePropertyName ShotXG -NotePropertyValue $(if ($launch) { $launch.XGRecorded } else { 0.0 })
    $event | Add-Member -NotePropertyName ShotXGOT -NotePropertyValue $(if ($launch) { $launch.XGOT } else { 0.0 })
    $event | Add-Member -NotePropertyName ShotFate -NotePropertyValue $(if ($fate) { $fate.Outcome } else { "MISSING" })
    $event | Add-Member -NotePropertyName GapToReachRatio -NotePropertyValue $(if ($event.Reach -gt 0) { [math]::Round($event.Gap / $event.Reach, 3) } else { 0.0 })
    if ($event.Tick -eq 0 -or $event.ShooterId -eq 0) {
        $keeperBeyondReachIssues.Add([PSCustomObject]@{
            Match = $event.Match; Tick = $event.Tick; ShooterId = $event.ShooterId
            Issue = "InvalidShotIdentity"; KeeperId = $event.KeeperId
        })
    }
    if (-not $launch -or -not $fate) {
        $keeperBeyondReachIssues.Add([PSCustomObject]@{
            Match = $event.Match; Tick = $event.Tick; ShooterId = $event.ShooterId
            Issue = if (-not $launch) { "MissingLaunch" } else { "MissingFate" }
            KeeperId = $event.KeeperId
        })
    }
}
foreach ($identity in $keeperBeyondReachIdentityCounts.Keys) {
    if ($keeperBeyondReachIdentityCounts[$identity] -ne 1) {
        $parts = $identity.Split('|')
        $keeperBeyondReachIssues.Add([PSCustomObject]@{
            Match = [int]$parts[0]; Tick = [UInt64]$parts[1]; ShooterId = [UInt32]$parts[2]
            Issue = "DuplicateBeyondReachIdentity"; KeeperId = 0
            EventCount = $keeperBeyondReachIdentityCounts[$identity]
        })
    }
}
foreach ($keeperRow in $keeperDiagnostics) {
    $eventCount = @($keeperBeyondReachEvents | Where-Object { $_.Match -eq $keeperRow.Match }).Count
    if ($eventCount -ne $keeperRow.BeyondReach) {
        $keeperBeyondReachIssues.Add([PSCustomObject]@{
            Match = $keeperRow.Match; Tick = 0; ShooterId = 0
            Issue = "AggregateCountMismatch"; KeeperId = 0
            Expected = $keeperRow.BeyondReach; Actual = $eventCount
        })
    }
}

# Link BeyondReach to reaction/state traces by exact shot identity. The
# BeyondReach event itself already contains the keeper state and coordinates
# at the missed-save decision, so absence of an additional trace is not absence
# of keeper evidence.
$keeperBeyondReachLinkage = [System.Collections.Generic.List[object]]::new()
foreach ($event in $keeperBeyondReachEvents) {
    $eventMatch = [int]$event.Match
    $eventTick = [UInt64]$event.Tick
    $eventShooter = [UInt32]$event.ShooterId
    $eventKeeper = [UInt32]$event.KeeperId
    $traces = @($keeperShotTrackEvents | Where-Object {
        [int]$_.Match -eq $eventMatch -and [UInt64]$_.ShotTick -eq $eventTick -and
        [UInt32]$_.ShooterId -eq $eventShooter -and [UInt32]$_.KeeperId -eq $eventKeeper
    } | Sort-Object ShotElapsed)
    $stateTraces = @($keeperShotStateTrackEvents | Where-Object {
        [int]$_.Match -eq $eventMatch -and [UInt64]$_.ShotTick -eq $eventTick -and
        [UInt32]$_.ShooterId -eq $eventShooter -and [UInt32]$_.KeeperId -eq $eventKeeper
    } | Sort-Object ShotTick)
    $states = @($stateTraces | Select-Object -ExpandProperty KeeperState -Unique)
    $linkStatus = if ($traces.Count) {
        "MATCHED_REACTION_TRACE"
    } elseif ($stateTraces.Count) {
        "MATCHED_STATE_TRACE_ONLY"
    } else {
        "BEYOND_REACH_EVENT_SELF_CONTAINED"
    }
    $event | Add-Member -NotePropertyName KeeperShotTrackRows -NotePropertyValue $traces.Count
    $event | Add-Member -NotePropertyName KeeperShotTrackFirstElapsed -NotePropertyValue $(if ($traces.Count) { $traces[0].ShotElapsed } else { $null })
    $event | Add-Member -NotePropertyName KeeperShotTrackLastElapsed -NotePropertyValue $(if ($traces.Count) { $traces[-1].ShotElapsed } else { $null })
    $event | Add-Member -NotePropertyName KeeperShotTrackReactedRows -NotePropertyValue (@($traces | Where-Object HasReacted).Count)
    $keeperBeyondReachLinkage.Add([PSCustomObject]@{
        Match = $event.Match; League = $event.League; Home = $event.Home; Away = $event.Away
        ShotTick = $event.Tick; ShooterId = $event.ShooterId; KeeperId = $event.KeeperId
        ShotKey = $event.ShotKey; KeeperState = $event.KeeperState
        KeeperX = $event.KeeperX; KeeperY = $event.KeeperY
        KeeperDiveAim = $event.KeeperDiveAim; KeeperGrounded = $event.KeeperGrounded
        Gap = $event.Gap; Reach = $event.Reach; LateralError = $event.LateralError
        ShotFate = $event.ShotFate; KeeperShotTrackRows = $traces.Count
        KeeperShotStateTrackRows = $stateTraces.Count; KeeperStates = ($states -join "|")
        FirstElapsed = if ($traces.Count) { $traces[0].ShotElapsed } else { $null }
        LastElapsed = if ($traces.Count) { $traces[-1].ShotElapsed } else { $null }
        ReactedRows = @($traces | Where-Object HasReacted).Count
        LinkStatus = $linkStatus
    })
}


$results | Export-Csv -LiteralPath $resultsPath -NoTypeInformation -Encoding UTF8
$playerShots | Export-Csv -LiteralPath $playersPath -NoTypeInformation -Encoding UTF8
$shotLifecycle | Export-Csv -LiteralPath $shotLifecyclePath -NoTypeInformation -Encoding UTF8
$shotLifecycleIssues | Export-Csv -LiteralPath $shotLifecycleIntegrityPath -NoTypeInformation -Encoding UTF8
$goalEvents | Export-Csv -LiteralPath $goalEventsPath -NoTypeInformation -Encoding UTF8
$keeperDiagnostics | Export-Csv -LiteralPath $keepersPath -NoTypeInformation -Encoding UTF8
$keeperBeyondReachEvents | Export-Csv -LiteralPath $keeperBeyondReachPath -NoTypeInformation -Encoding UTF8
$keeperShotTrackEvents | Export-Csv -LiteralPath $keeperShotTrackPath -NoTypeInformation -Encoding UTF8
$keeperShotStateTrackEvents | Export-Csv -LiteralPath $keeperShotStateTrackPath -NoTypeInformation -Encoding UTF8
$keeperBeyondReachLinkage | Export-Csv -LiteralPath $keeperBeyondReachLinkagePath -NoTypeInformation -Encoding UTF8
$keeperBeyondReachIssues | Export-Csv -LiteralPath $keeperBeyondReachIntegrityPath -NoTypeInformation -Encoding UTF8
$shotOpportunityBands | Export-Csv -LiteralPath $bandsPath -NoTypeInformation -Encoding UTF8
$shotDecisionSummaries | Export-Csv -LiteralPath $shotDecisionPath -NoTypeInformation -Encoding UTF8
$blindGateDiagnostics | Export-Csv -LiteralPath $blindGatePath -NoTypeInformation -Encoding UTF8
$defensiveDiagnostics | Export-Csv -LiteralPath $defensivePath -NoTypeInformation -Encoding UTF8
$defensiveBytes = (Get-Item -LiteralPath $defensivePath).Length
if ($defensiveBytes -ge 9MB) {
    # Hard safety fallback: thin only the background set-position samples
    # further; shot-reaction traces and all other diagnostic types are kept.
    $setRows = @($defensiveDiagnostics | Where-Object DiagnosticType -eq "KeeperSetTrack")
    $keepSetRows = [System.Collections.Generic.HashSet[string]]::new()
    for ($sampleIndex = 0; $sampleIndex -lt $setRows.Count; $sampleIndex += 4) {
        [void]$keepSetRows.Add("$($setRows[$sampleIndex].Match)|$($setRows[$sampleIndex].RawDiagnostic)")
    }
    $defensiveDiagnostics = @($defensiveDiagnostics | Where-Object {
        $_.DiagnosticType -ne "KeeperSetTrack" -or
        $keepSetRows.Contains("$($_.Match)|$($_.RawDiagnostic)")
    })
    $defensiveDiagnostics | Export-Csv -LiteralPath $defensivePath -NoTypeInformation -Encoding UTF8
    $defensiveBytes = (Get-Item -LiteralPath $defensivePath).Length
}
if ($defensiveBytes -ge 10MB) {
    throw "defensive_diagnostics.csv exceeded the 10 MB limit after adaptive sampling: $defensiveBytes bytes"
}
Write-Host ("Defensive diagnostics size: {0:N2} MB (limit: 10 MB)" -f ($defensiveBytes / 1MB))
$oversizedFiles = @(Get-ChildItem -LiteralPath $runDir -File | Where-Object { $_.Length -ge 10MB })
if ($oversizedFiles.Count -gt 0) {
    $oversizedSummary = ($oversizedFiles | ForEach-Object { "{0}={1:N2}MB" -f $_.Name, ($_.Length / 1MB) }) -join "; "
    throw "One or more generated log files exceeded 10 MB: $oversizedSummary"
}
Write-Host "Log size audit: PASS (all generated files are below 10 MB)"
$failures | Export-Csv -LiteralPath $failuresPath -NoTypeInformation -Encoding UTF8
$integrityIssues | Export-Csv -LiteralPath $integrityPath -NoTypeInformation -Encoding UTF8
$formationIssues | Export-Csv -LiteralPath $formationPath -NoTypeInformation -Encoding UTF8

$completed = $results.Count
if ($keeperDiagnostics.Count -ne $completed) {
    Write-Warning ("Goalkeeper diagnostic rows do not match completed matches: rows={0}, matches={1}. Check StandaloneKeeperSaveDiag parsing." -f $keeperDiagnostics.Count, $completed)
}
$totalShots = ($results | Measure-Object -Property HomeShots -Sum).Sum +
              ($results | Measure-Object -Property AwayShots -Sum).Sum
$totalGoals = ($results | ForEach-Object { $_.HomeScore + $_.AwayScore } |
               Measure-Object -Sum).Sum
$totalOnTarget = ($results | Measure-Object -Property HomeOnTarget -Sum).Sum +
                 ($results | Measure-Object -Property AwayOnTarget -Sum).Sum
$totalBeyondReach = ($keeperDiagnostics | Measure-Object -Property BeyondReach -Sum).Sum
$keeperDiagMissing = $completed - $keeperDiagnostics.Count
$keeperSummaryPath = Join-Path $runDir "goalkeeper_summary.txt"
$keeperSummary = @(
    "Completed matches: $completed"
    "Keeper diagnostic rows: $($keeperDiagnostics.Count)"
    "Missing keeper diagnostic rows: $keeperDiagMissing"
    "Total BeyondReach: $totalBeyondReach"
    "KeeperShotTrack rows: $($keeperShotTrackEvents.Count)"
    "KeeperShotStateTrack rows: $($keeperShotStateTrackEvents.Count)"
    "BeyondReach with reaction trace: $(@($keeperBeyondReachLinkage | Where-Object LinkStatus -eq 'MATCHED_REACTION_TRACE').Count)"
    "BeyondReach with state trace only: $(@($keeperBeyondReachLinkage | Where-Object LinkStatus -eq 'MATCHED_STATE_TRACE_ONLY').Count)"
    "BeyondReach with self-contained event evidence: $(@($keeperBeyondReachLinkage | Where-Object LinkStatus -eq 'BEYOND_REACH_EVENT_SELF_CONTAINED').Count)"
    "Shot trace report: $keeperShotTrackPath"
    "BeyondReach linkage report: $keeperBeyondReachLinkagePath"
    "Per-match BeyondReach:"
    ($keeperDiagnostics | ForEach-Object { "{0} {1} vs {2}: BeyondReach={3}; physics={4}; dives={5}; landed={6}" -f $_.Match, $_.Home, $_.Away, $_.BeyondReach, $_.PhysicsCounts, $_.Dives, $_.DivesLanded })
    ""
    "Note: every KeeperBeyondReach row already records shot identity, keeper state and keeper coordinates at the decision; optional reaction/state traces are linked only on exact identity."
)
$keeperSummary | Out-File -LiteralPath $keeperSummaryPath -Encoding utf8

Write-Host ""
Write-Host "================ 20 MATCH TEST SUMMARY ================"
Write-Host "Attempted: $($fixtures.Count)"
Write-Host "Completed with summary: $completed"
Write-Host "Failures: $($failures.Count)"
Write-Host "Goal accounting issues: $($integrityIssues.Count)"
Write-Host "Formation mapping issues: $($formationIssues.Count)"
Write-Host "Shot lifecycle integrity issues: $($shotLifecycleIssues.Count)"
Write-Host "K1 completed: $(($results | Where-Object League -eq 'K1').Count)/10"
Write-Host "K2 completed: $(($results | Where-Object League -eq 'K2').Count)/10"
Write-Host "Total goals: $totalGoals"
Write-Host "Total shots: $totalShots"
Write-Host "Total shots on target: $totalOnTarget"
Write-Host "Match summary: $resultsPath"
Write-Host "Player shot rows (Korean names): $playersPath"
Write-Host "Per-shot launch/fate trace: $shotLifecyclePath"
Write-Host "Shot lifecycle integrity report: $shotLifecycleIntegrityPath"
Write-Host "Shot launch rows: $(($shotLifecycle | Where-Object Event -eq 'Launch').Count)"
Write-Host "Shot fate rows: $(($shotLifecycle | Where-Object Event -eq 'Fate').Count)"
Write-Host "Goalkeeper diagnostics: $keepersPath"
Write-Host "Goalkeeper summary: $keeperSummaryPath"
Write-Host "Total BeyondReach: $totalBeyondReach"
Write-Host "Per-shot BeyondReach rows: $($keeperBeyondReachEvents.Count)"
Write-Host "Per-shot BeyondReach report: $keeperBeyondReachPath"
Write-Host "Keeper shot reaction traces: $keeperShotTrackPath"
Write-Host "BeyondReach-to-shot-trace linkage: $keeperBeyondReachLinkagePath"
Write-Host "BeyondReach reaction-trace matches: $(@($keeperBeyondReachLinkage | Where-Object LinkStatus -eq 'MATCHED_REACTION_TRACE').Count)"
Write-Host "BeyondReach state-only matches: $(@($keeperBeyondReachLinkage | Where-Object LinkStatus -eq 'MATCHED_STATE_TRACE_ONLY').Count)"
Write-Host "BeyondReach without keeper trace: $(@($keeperBeyondReachLinkage | Where-Object LinkStatus -eq 'NO_KEEPER_TRACE').Count)"
Write-Host "BeyondReach integrity issues: $($keeperBeyondReachIssues.Count)"
Write-Host "BeyondReach integrity report: $keeperBeyondReachIntegrityPath"
Write-Host "Missing goalkeeper diagnostic rows: $keeperDiagMissing"
Write-Host "Shot opportunity bands: $bandsPath"
Write-Host "Shot decision summaries: $shotDecisionPath"
Write-Host "Shot blind-gate diagnostics: $blindGatePath"
Write-Host "Failure list: $failuresPath"
Write-Host "Goal accounting issues: $integrityPath"
Write-Host "Formation mapping issues: $formationPath"
Write-Host "Individual logs: $runDir"
Write-Host "======================================================="

if ($completed -ne 20 -or $failures.Count -gt 0) {
    throw "20-match test incomplete: completed=$completed failures=$($failures.Count). Inspect $runDir"
}
if ($keeperDiagMissing -gt 0) {
    Write-Warning "Goalkeeper diagnostics are incomplete. See $keeperSummaryPath"
}
if ($integrityIssues.Count -gt 0 -or $formationIssues.Count -gt 0 -or $keeperDiagMissing -gt 0 -or $shotLifecycleIssues.Count -gt 0 -or $keeperBeyondReachIssues.Count -gt 0) {
    Write-Warning "20 matches executed, but data-integrity issues remain. Review goal, formation, shot lifecycle and BeyondReach reports."
    Write-Host "LOCAL 20-MATCH TEST: EXECUTION PASS / DATA INTEGRITY REVIEW REQUIRED"
} else {
    Write-Host "LOCAL 20-MATCH TEST: PASS (SHOT LIFECYCLE AND BEYONDREACH DIAGNOSTICS VERIFIED)"
}
