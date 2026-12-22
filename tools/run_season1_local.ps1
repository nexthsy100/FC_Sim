$ErrorActionPreference = "Stop"

$godot = $env:GODOT_EXE
$projectRoot = $env:FC_SIM_SEASON1_PROJECT_ROOT
$logPath = $env:FC_SIM_SEASON1_LOG_FILE
$scenePath = $env:FC_SIM_SEASON1_SCENE
if ([string]::IsNullOrWhiteSpace($scenePath)) { $scenePath = "res://tools/run_season1_local.tscn" }

if ([string]::IsNullOrWhiteSpace($godot) -or [string]::IsNullOrWhiteSpace($projectRoot) -or [string]::IsNullOrWhiteSpace($logPath)) {
    Write-Host "[FAIL] STAGE=POWERSHELL_SETUP EXIT_CODE=10 CAUSE=Missing Godot/project/log environment variables"
    exit 10
}

$writer = $null
$process = $null
$exitCode = 11
$processStarted = Get-Date
$timeoutSeconds = 360
if (-not [string]::IsNullOrWhiteSpace($env:FC_SIM_SEASON1_TIMEOUT_SECONDS)) {
    $parsedTimeout = 0
    if ([int]::TryParse($env:FC_SIM_SEASON1_TIMEOUT_SECONDS, [ref]$parsedTimeout) -and $parsedTimeout -ge 60 -and $parsedTimeout -le 7200) {
        $timeoutSeconds = $parsedTimeout
    }
}
$timedOut = $false
$stdoutPath = "$logPath.stdout.tmp"
$stderrPath = "$logPath.stderr.tmp"
$stats = @{ Seen = 0; Kept = 0; KeeperSetTrackOmitted = 0; EngineTickTraceOmitted = 0 }

function Write-FilteredOutput {
    param([string]$Path, [string]$Stream, [System.IO.StreamWriter]$LogWriter)
    if (-not [System.IO.File]::Exists($Path)) { return }
    foreach ($line in [System.IO.File]::ReadLines($Path)) {
        $stats.Seen++
        if ($line -match '^\[FC_Sim\]\[KeeperSetTrack\]') {
            $stats.KeeperSetTrackOmitted++
            continue
        }
        if ($line -match '^\[FC_Sim\]\[NativeEngineStage\] stage=(ENGINE_ADVANCE_BEGIN|ENGINE_ADVANCE_RETURN|ENGINE_PLAY_PROGRESS)\b') {
            $stats.EngineTickTraceOmitted++
            continue
        }
        $keep = ($Stream -eq "STDERR") -or ($line -match '\[Season1\]|\[Season1Smoke\]|\[FixturePersistence\]|\[NativeFixtureIntegration\]|\[FixtureMatchRunner\].*DATE_SIMULATION_BATCH_COMPLETE|\[(TestDatabase|SeasonSchedule|PlayerCareerState|PlayerCareerStats|CareerProfile|GameState|LeagueStandings)\]|\[FC_Sim\]\[(KLeagueRoster|MatchTacticsMap|ShotDecisionConfig|MatchSetup|GoalkeeperTakeBallExitDiag|AttackCensus|ForwardShotDecisionDiag|ForwardShotDistanceBand|ForwardShotFactorByDistance|NativeEngineStage|SessionTrace|TickTrace)\]|Godot Engine|ERROR|FAILED|WARNING|Parse Error')
        if ($keep) {
            $LogWriter.WriteLine("[GODOT_$Stream] $line")
            $stats.Kept++
        }
    }
    $LogWriter.Flush()
}

try {
    $logDirectory = [System.IO.Path]::GetDirectoryName($logPath)
    if (-not [string]::IsNullOrWhiteSpace($logDirectory) -and -not [System.IO.Directory]::Exists($logDirectory)) {
        [System.IO.Directory]::CreateDirectory($logDirectory) | Out-Null
    }
    foreach ($tempPath in @($stdoutPath, $stderrPath)) {
        if ([System.IO.File]::Exists($tempPath)) { [System.IO.File]::Delete($tempPath) }
    }

    $writer = [System.IO.StreamWriter]::new($logPath, $false, [System.Text.UTF8Encoding]::new($false))
    $writer.AutoFlush = $true
    $writer.WriteLine("[Season1] CAPTURE_SCRIPT_VERSION=3")
    $writer.WriteLine("[Season1] GODOT_PROCESS_START=$($processStarted.ToString('o'))")
    $writer.WriteLine("[Season1] GODOT_EXE=$godot")
    $writer.WriteLine("[Season1] PROJECT_ROOT=$projectRoot")
    $writer.WriteLine("[Season1] GODOT_TIMEOUT_SECONDS=$timeoutSeconds")
    Write-Host "[INFO] CAPTURE_SCRIPT_VERSION=3"
    Write-Host "[INFO] Starting Godot with file-backed stdout/stderr capture."

    $argumentLine = '--headless --path "' + $projectRoot + '" "' + $scenePath + '"'
    $process = Start-Process -FilePath $godot -ArgumentList $argumentLine -WorkingDirectory $projectRoot -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath -PassThru
    $writer.WriteLine("[Season1] GODOT_PROCESS_ID=$($process.Id)")
    $writer.WriteLine("[Season1] GODOT_PROCESS_STARTED=true")
    Write-Host "[INFO] GODOT_PROCESS_ID=$($process.Id)"

    $lastHeartbeat = Get-Date
    while (-not $process.HasExited) {
        $elapsedSeconds = ((Get-Date) - $processStarted).TotalSeconds
        if ($elapsedSeconds -ge $timeoutSeconds) {
            $timedOut = $true
            Write-Host "[FAIL] STAGE=GODOT_RUNTIME_TIMEOUT EXIT_CODE=124 TIMEOUT_SECONDS=$timeoutSeconds"
            try {
                Stop-Process -Id $process.Id -Force -ErrorAction Stop
                $writer.WriteLine("[Season1] GODOT_TIMEOUT_PROCESS_TERMINATED=true")
            } catch {
                $writer.WriteLine("[Season1] GODOT_TIMEOUT_TERMINATION_ERROR=$($_.Exception.Message)")
            }
            break
        }
        if (((Get-Date) - $lastHeartbeat).TotalSeconds -ge 10) {
            $elapsed = [int]((Get-Date) - $processStarted).TotalSeconds
            $writer.WriteLine("[Season1] GODOT_PROCESS_HEARTBEAT elapsed_seconds=$elapsed still_running=true")
            Write-Host "[INFO] GODOT_RUNNING elapsed_seconds=$elapsed"
            $lastHeartbeat = Get-Date
        }
        Start-Sleep -Milliseconds 500
        $process.Refresh()
    }

    try { $process.WaitForExit() } catch {}
    if ($timedOut) { $exitCode = 124 } else { $exitCode = [int]$process.ExitCode }
    Write-FilteredOutput -Path $stdoutPath -Stream "STDOUT" -LogWriter $writer
    Write-FilteredOutput -Path $stderrPath -Stream "STDERR" -LogWriter $writer

    $exitHex = '{0:X8}' -f ([uint32]([int64]$exitCode -band 0xFFFFFFFF))
    $writer.WriteLine("[Season1] GODOT_PROCESS_EXIT_CODE=$exitCode EXIT_CODE_HEX=0x$exitHex")
    Write-Host "[INFO] GODOT_PROCESS_EXIT_CODE=$exitCode EXIT_CODE_HEX=0x$exitHex"

    if ($exitCode -eq 0) {
        $writer.Flush()
        $logText = [System.IO.File]::ReadAllText($stdoutPath)
        $isSmoke = -not [string]::IsNullOrWhiteSpace($env:FC_SIM_SEASON1_SMOKE_FIXTURE_ID)
        $customMarker = $env:FC_SIM_SEASON1_COMPLETION_MARKER
        $successMarker = if (-not [string]::IsNullOrWhiteSpace($customMarker)) { $customMarker } elseif ($isSmoke) { "[Season1Smoke] [100%] SINGLE_FIXTURE_SMOKE_COMPLETE" } else { "[Season1] [100%] SEASON1_LOCAL_SIMULATION_COMPLETE" }
        if ($logText -notmatch [regex]::Escape($successMarker)) {
            $exitCode = 13
            $writer.WriteLine("[Season1] RUN_COMPLETION_MARKER_MISSING expected=$successMarker")
            Write-Host "[FAIL] STAGE=VERIFY_RUN_COMPLETION EXIT_CODE=13 CAUSE=Godot exited zero but required completion marker was not found"
        } elseif ($logText -match "SEASON1_FAILED STAGE=") {
            $exitCode = 14
            $writer.WriteLine("[Season1] FAILURE_MARKER_PRESENT despite zero process exit")
            Write-Host "[FAIL] STAGE=VERIFY_RUN_COMPLETION EXIT_CODE=14 CAUSE=Failure marker found in run log"
        } else {
            Write-Host "[INFO] RUN_COMPLETION_MARKER_CONFIRMED=$successMarker"
        }
    }

    if ($exitCode -ne 0) {
        $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT_SCAN_BEGIN")
        try {
            $events = Get-WinEvent -FilterHashtable @{ LogName = "Application"; Id = @(1000, 1001); StartTime = $processStarted.AddSeconds(-3) } -ErrorAction Stop | Where-Object { $_.Message -match [regex]::Escape([System.IO.Path]::GetFileName($godot)) } | Select-Object -First 8
            if ($events) {
                foreach ($event in $events) {
                    $eventText = ($event.Message -replace '[\r\n]+', ' ').Trim()
                    $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT id=$($event.Id) time=$($event.TimeCreated.ToString('o')) record_id=$($event.RecordId) message=$eventText")
                    Write-Host "[CRASH] EVENT_ID=$($event.Id) TIME=$($event.TimeCreated.ToString('o'))"
                    Write-Host "[CRASH] $eventText"
                }
            } else {
                $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT_NONE matching_application_events_found=true")
                Write-Host "[INFO] No matching Windows Application Error/WER event was found."
            }
        } catch {
            $eventError = $_.Exception.Message -replace '[\r\n]+', ' '
            $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT_SCAN_ERROR=$eventError")
            Write-Host "[WARN] Windows crash-event query unavailable: $eventError"
        }
        $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT_SCAN_END")
    }
} catch {
    $exceptionMessage = $_.Exception.ToString() -replace '[\r\n]+', ' '
    Write-Host "[FAIL] STAGE=GODOT_PROCESS_CAPTURE EXIT_CODE=11 CAUSE=$exceptionMessage"
    if ($null -ne $writer) {
        try { $writer.WriteLine("[Season1] GODOT_PROCESS_CAPTURE_EXCEPTION=$exceptionMessage") } catch {}
    }
    $exitCode = 11
} finally {
    if ($null -ne $writer) {
        try {
            $writer.WriteLine("[Season1] LOG_FILTER_SUMMARY kept=$($stats.Kept) total_seen=$($stats.Seen) omitted=$($stats.Seen - $stats.Kept) keeper_set_track_omitted=$($stats.KeeperSetTrackOmitted) engine_tick_trace_omitted=$($stats.EngineTickTraceOmitted)")
            $writer.WriteLine("[Season1] CAPTURE_FINISHED=$((Get-Date).ToString('o'))")
            $writer.Flush()
            $writer.Dispose()
        } catch {
            Write-Host "[FAIL] STAGE=LOG_FINALIZATION EXIT_CODE=15 CAUSE=$($_.Exception.Message)"
        }
    }
    if ($null -ne $process) { $process.Dispose() }
    foreach ($tempPath in @($stdoutPath, $stderrPath)) {
        if ([System.IO.File]::Exists($tempPath)) {
            try { [System.IO.File]::Delete($tempPath) } catch { Write-Host "[WARN] Could not delete temporary capture file $tempPath : $($_.Exception.Message)" }
        }
    }
}

Write-Host "[INFO] FILTERED_LOG=$logPath"
exit $exitCode
