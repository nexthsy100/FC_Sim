$ErrorActionPreference = "Continue"
$godot = $env:GODOT_EXE
$projectRoot = $env:FC_SIM_SEASON1_PROJECT_ROOT
$logPath = $env:FC_SIM_SEASON1_LOG_FILE
if ([string]::IsNullOrWhiteSpace($godot) -or [string]::IsNullOrWhiteSpace($projectRoot) -or [string]::IsNullOrWhiteSpace($logPath)) {
    Write-Host "[FAIL] STAGE=POWERSHELL_SETUP EXIT_CODE=10 CAUSE=Missing Godot/project/log environment variables"
    exit 10
}
$writer = $null
$seen = 0
$kept = 0
$keeperSetTrackOmitted = 0
$exitCode = 1
$processStarted = Get-Date
$syncRoot = New-Object System.Object
$process = $null
$writeFilteredLine = {
    param([string]$line)
    [System.Threading.Monitor]::Enter($syncRoot)
    try {
        $script:seen++
        if ($line -match '^\[FC_Sim\]\[KeeperSetTrack\]') {
            $script:keeperSetTrackOmitted++
            return
        }
        $keep = $line -match '\[Season1\]|\[Season1Smoke\]|\[FixtureMatchRunner\].*DATE_SIMULATION_BATCH_COMPLETE|\[(TestDatabase|SeasonSchedule|PlayerCareerState|PlayerCareerStats|CareerProfile|GameState|LeagueStandings)\]|\[FC_Sim\]\[(KLeagueRoster|MatchTacticsMap|ShotDecisionConfig|MatchSetup|GoalkeeperTakeBallExitDiag|AttackCensus|ForwardShotDecisionDiag|ForwardShotDistanceBand|ForwardShotFactorByDistance|NativeEngineStage|SessionTrace|TickTrace)\]|Godot Engine|ERROR|FAILED|WARNING|Parse Error'
        if ($keep) {
            $writer.WriteLine($line)
            $writer.Flush()
            $script:kept++
        }
    } finally {
        [System.Threading.Monitor]::Exit($syncRoot)
    }
}
try {
    $writer = [System.IO.StreamWriter]::new($logPath, $false, [System.Text.UTF8Encoding]::new($false))
    Write-Host "[INFO] Streaming filtered Godot output directly; no raw temporary logs are created."
    $writer.WriteLine("[Season1] GODOT_PROCESS_START=$($processStarted.ToString('o'))")
    $writer.Flush()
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
    $stdoutHandler = [System.Diagnostics.DataReceivedEventHandler]{
        param($sender, $eventArgs)
        if ($null -ne $eventArgs.Data) { & $writeFilteredLine $eventArgs.Data }
    }
    $stderrHandler = [System.Diagnostics.DataReceivedEventHandler]{
        param($sender, $eventArgs)
        if ($null -ne $eventArgs.Data) { & $writeFilteredLine $eventArgs.Data }
    }
    $process.add_OutputDataReceived($stdoutHandler)
    $process.add_ErrorDataReceived($stderrHandler)
    if (-not $process.Start()) { throw "Godot process did not start." }
    $process.BeginOutputReadLine()
    $process.BeginErrorReadLine()
    $process.WaitForExit()
    $process.WaitForExit()
    $exitCode = [int]$process.ExitCode
    $exitHex = '{0:X8}' -f ([uint32]([int64]$exitCode -band 0xFFFFFFFF))
    $writer.WriteLine("[Season1] GODOT_PROCESS_EXIT_CODE=$exitCode EXIT_CODE_HEX=0x$exitHex")
    $writer.WriteLine("[Season1] GODOT_PROCESS_ID=$($process.Id)")
    $writer.Flush()
    Write-Host "[INFO] GODOT_PROCESS_EXIT_CODE=$exitCode EXIT_CODE_HEX=0x$exitHex"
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
        $writer.Flush()
    }
} catch {
    $exceptionMessage = $_.Exception.ToString() -replace '[\r\n]+', ' '
    Write-Host "[FAIL] STAGE=GODOT_PROCESS_CAPTURE EXIT_CODE=11 CAUSE=$exceptionMessage"
    if ($null -ne $writer) {
        $writer.WriteLine("[Season1] GODOT_PROCESS_CAPTURE_EXCEPTION=$exceptionMessage")
        $writer.Flush()
    }
    $exitCode = 11
} finally {
    if ($null -ne $writer) {
        $writer.WriteLine("[Season1] LOG_FILTER_SUMMARY kept=$kept total_seen=$seen omitted=$($seen - $kept) keeper_set_track_omitted=$keeperSetTrackOmitted")
        $writer.Dispose()
    }
    if ($null -ne $process) { $process.Dispose() }
}
Write-Host "[INFO] FILTERED_LOG=$logPath"
exit $exitCode
