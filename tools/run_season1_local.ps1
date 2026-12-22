$ErrorActionPreference = "Stop"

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
$process = $null
$exitCode = 11
$processStarted = Get-Date
$stats = @{ Seen = 0; Kept = 0; KeeperSetTrackOmitted = 0 }
$queue = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()

$writeFilteredLine = {
    param([object]$entry)

    $line = [string]$entry.Line
    $stats.Seen++

    if ($line -match '^\[FC_Sim\]\[KeeperSetTrack\]') {
        $stats.KeeperSetTrackOmitted++
        return
    }

    $keep = ($entry.Stream -eq "STDERR") -or
        ($line -match '\[Season1\]|\[Season1Smoke\]|\[FixtureMatchRunner\].*DATE_SIMULATION_BATCH_COMPLETE|\[(TestDatabase|SeasonSchedule|PlayerCareerState|PlayerCareerStats|CareerProfile|GameState|LeagueStandings)\]|\[FC_Sim\]\[(KLeagueRoster|MatchTacticsMap|ShotDecisionConfig|MatchSetup|GoalkeeperTakeBallExitDiag|AttackCensus|ForwardShotDecisionDiag|ForwardShotDistanceBand|ForwardShotFactorByDistance|NativeEngineStage|SessionTrace|TickTrace)\]|Godot Engine|ERROR|FAILED|WARNING|Parse Error')

    if ($keep) {
        $writer.WriteLine("[GODOT_$($entry.Stream)] $line")
        $writer.Flush()
        $stats.Kept++
    }
}.GetNewClosure()

try {
    $logDirectory = [System.IO.Path]::GetDirectoryName($logPath)
    if (-not [string]::IsNullOrWhiteSpace($logDirectory) -and
        -not [System.IO.Directory]::Exists($logDirectory)) {
        [System.IO.Directory]::CreateDirectory($logDirectory) | Out-Null
    }

    $writer = [System.IO.StreamWriter]::new(
        $logPath,
        $false,
        [System.Text.UTF8Encoding]::new($false)
    )

    $writer.WriteLine("[Season1] CAPTURE_SCRIPT_VERSION=2")
    $writer.WriteLine("[Season1] GODOT_PROCESS_START=$($processStarted.ToString('o'))")
    $writer.WriteLine("[Season1] GODOT_EXE=$godot")
    $writer.WriteLine("[Season1] PROJECT_ROOT=$projectRoot")
    $writer.Flush()

    Write-Host "[INFO] CAPTURE_SCRIPT_VERSION=2"
    Write-Host "[INFO] Starting Godot; filtered output is streamed directly to the run log."

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $godot
    $startInfo.Arguments = '--headless --path "' + $projectRoot + '" res://tools/run_season1_local.tscn'
    $startInfo.WorkingDirectory = $projectRoot
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo

    $stdoutCallback = {
        param($sender, $eventArgs)
        if ($null -ne $eventArgs.Data) {
            $queue.Enqueue([pscustomobject]@{ Stream = "STDOUT"; Line = $eventArgs.Data })
        }
    }.GetNewClosure()

    $stderrCallback = {
        param($sender, $eventArgs)
        if ($null -ne $eventArgs.Data) {
            $queue.Enqueue([pscustomobject]@{ Stream = "STDERR"; Line = $eventArgs.Data })
        }
    }.GetNewClosure()

    $stdoutHandler = [System.Diagnostics.DataReceivedEventHandler]$stdoutCallback
    $stderrHandler = [System.Diagnostics.DataReceivedEventHandler]$stderrCallback
    $process.add_OutputDataReceived($stdoutHandler)
    $process.add_ErrorDataReceived($stderrHandler)

    if (-not $process.Start()) {
        throw "Godot process did not start."
    }

    $writer.WriteLine("[Season1] GODOT_PROCESS_ID=$($process.Id)")
    $writer.WriteLine("[Season1] GODOT_PROCESS_STARTED=true")
    $writer.Flush()
    Write-Host "[INFO] GODOT_PROCESS_ID=$($process.Id)"

    $process.BeginOutputReadLine()
    $process.BeginErrorReadLine()

    $lastHeartbeat = Get-Date
    while (-not $process.WaitForExit(500)) {
        $entry = $null
        while ($queue.TryDequeue([ref]$entry)) {
            & $writeFilteredLine $entry
            $entry = $null
        }

        if (((Get-Date) - $lastHeartbeat).TotalSeconds -ge 10) {
            $elapsed = [int]((Get-Date) - $processStarted).TotalSeconds
            $writer.WriteLine("[Season1] GODOT_PROCESS_HEARTBEAT elapsed_seconds=$elapsed still_running=true")
            $writer.Flush()
            Write-Host "[INFO] GODOT_RUNNING elapsed_seconds=$elapsed"
            $lastHeartbeat = Get-Date
        }
    }

    # WaitForExit() without a timeout also waits for asynchronous output callbacks to finish.
    $process.WaitForExit()

    $entry = $null
    while ($queue.TryDequeue([ref]$entry)) {
        & $writeFilteredLine $entry
        $entry = $null
    }

    $exitCode = [int]$process.ExitCode
    $exitHex = '{0:X8}' -f ([uint32]([int64]$exitCode -band 0xFFFFFFFF))
    $writer.WriteLine("[Season1] GODOT_PROCESS_EXIT_CODE=$exitCode EXIT_CODE_HEX=0x$exitHex")
    $writer.Flush()
    Write-Host "[INFO] GODOT_PROCESS_EXIT_CODE=$exitCode EXIT_CODE_HEX=0x$exitHex"

    if ($exitCode -ne 0) {
        $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT_SCAN_BEGIN")
        try {
            $events = Get-WinEvent -FilterHashtable @{
                LogName = "Application"
                Id = @(1000, 1001)
                StartTime = $processStarted.AddSeconds(-3)
            } -ErrorAction Stop |
                Where-Object { $_.Message -match [regex]::Escape([System.IO.Path]::GetFileName($godot)) } |
                Select-Object -First 8

            if ($events) {
                foreach ($event in $events) {
                    $eventText = ($event.Message -replace '[\r\n]+', ' ').Trim()
                    $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT id=$($event.Id) time=$($event.TimeCreated.ToString('o')) record_id=$($event.RecordId) message=$eventText")
                    Write-Host "[CRASH] EVENT_ID=$($event.Id) TIME=$($event.TimeCreated.ToString('o'))"
                    Write-Host "[CRASH] $eventText"
                }
            }
            else {
                $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT_NONE matching_application_events_found=true")
                Write-Host "[INFO] No matching Windows Application Error/WER event was found."
            }
        }
        catch {
            $eventError = $_.Exception.Message -replace '[\r\n]+', ' '
            $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT_SCAN_ERROR=$eventError")
            Write-Host "[WARN] Windows crash-event query unavailable: $eventError"
        }
        $writer.WriteLine("[Season1] WINDOWS_CRASH_EVENT_SCAN_END")
        $writer.Flush()
    }
}
catch {
    $exceptionMessage = $_.Exception.ToString() -replace '[\r\n]+', ' '
    Write-Host "[FAIL] STAGE=GODOT_PROCESS_CAPTURE EXIT_CODE=11 CAUSE=$exceptionMessage"

    if ($null -ne $writer) {
        try {
            $writer.WriteLine("[Season1] GODOT_PROCESS_CAPTURE_EXCEPTION=$exceptionMessage")
            $writer.Flush()
        }
        catch {
            Write-Host "[WARN] Could not write capture exception to log: $($_.Exception.Message)"
        }
    }

    $exitCode = 11
}
finally {
    if ($null -ne $writer) {
        try {
            $writer.WriteLine("[Season1] LOG_FILTER_SUMMARY kept=$($stats.Kept) total_seen=$($stats.Seen) omitted=$($stats.Seen - $stats.Kept) keeper_set_track_omitted=$($stats.KeeperSetTrackOmitted)")
            $writer.WriteLine("[Season1] CAPTURE_FINISHED=$((Get-Date).ToString('o'))")
            $writer.Flush()
            $writer.Dispose()
        }
        catch {
            Write-Host "[WARN] Log finalization failed: $($_.Exception.Message)"
        }
    }

    if ($null -ne $process) {
        $process.Dispose()
    }
}

Write-Host "[INFO] FILTERED_LOG=$logPath"
exit $exitCode
