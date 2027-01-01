param(
    [Parameter(Mandatory = $true)][string]$ManifestPath,
    [Parameter(Mandatory = $true)][string]$Filter,
    [Parameter(Mandatory = $true)][string]$LogPath,
    [string]$ProgressPath = "",
    [Parameter(Mandatory = $true)][string]$StdoutPath,
    [Parameter(Mandatory = $true)][string]$StderrPath,
    [Parameter(Mandatory = $true)][string]$CaseLabel,
    [string]$ResultPath = "",
    [int]$ExpectedSamples = 0,
    [int]$ExpectedTests = 0,
    [int]$TestThreads = 1
)

$ErrorActionPreference = "Stop"
$script:lastProgressRow = 0
$script:utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Add-LogLine([string]$Line) {
    [System.IO.File]::AppendAllText($LogPath, $Line + [Environment]::NewLine, $script:utf8NoBom)
}

function Add-LogText([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        $content = [System.IO.File]::ReadAllText($Path)
        if ($content.Length -gt 0) {
            [System.IO.File]::AppendAllText($LogPath, $content)
        }
    }
}

function Emit-NewProgress {
    if ([string]::IsNullOrWhiteSpace($ProgressPath) -or
        -not (Test-Path -LiteralPath $ProgressPath)) {
        return
    }

    $rows = @(Get-Content -LiteralPath $ProgressPath)
    while ($script:lastProgressRow -lt $rows.Count) {
        $line = $rows[$script:lastProgressRow]
        $parts = $line -split '\|'
        if ($parts.Count -ne 3 -or $parts[1] -notmatch '^\d+$' -or $parts[2] -notmatch '^\d+$') {
            break
        }
        $script:lastProgressRow++
        if ([int]$parts[1] -gt 0) {
            $message = "[PROGRESS] {0}/{1}" -f $parts[1], $parts[2]
            Write-Host $message
            Add-LogLine ("[{0}] {1}" -f $CaseLabel, $message)
        }
    }
}

try {
    foreach ($path in @($StdoutPath, $StderrPath, $ProgressPath, $ResultPath)) {
        if (-not [string]::IsNullOrWhiteSpace($path) -and
            (Test-Path -LiteralPath $path)) {
            Remove-Item -LiteralPath $path -Force
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($ProgressPath)) {
        $env:FC_SIM_EVENT_TEST_PROGRESS_FILE = $ProgressPath
    } else {
        Remove-Item Env:FC_SIM_EVENT_TEST_PROGRESS_FILE -ErrorAction SilentlyContinue
    }

    $cargoCommand = Get-Command cargo -CommandType Application -ErrorAction Stop
    $cargoPath = $cargoCommand.Source
    if ([string]::IsNullOrWhiteSpace($cargoPath)) {
        throw "CARGO_EXECUTABLE_PATH_NOT_RESOLVED"
    }

    $arguments = 'test --manifest-path "{0}" --features match-logs --lib "{1}" -- --test-threads={2}' -f $ManifestPath, $Filter, $TestThreads
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $cargoPath
    $startInfo.Arguments = $arguments
    $startInfo.WorkingDirectory = (Get-Location).Path
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    if (-not $process.Start()) {
        throw "CARGO_PROCESS_START_FAILED"
    }

    # Drain both redirected streams asynchronously to avoid pipe deadlocks.
    # Using Process directly also avoids the Windows Start-Process ExitCode
    # null behavior seen with -NoNewWindow and redirected streams.
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()

    while (-not $process.HasExited) {
        Emit-NewProgress
        Start-Sleep -Milliseconds 200
    }
    $process.WaitForExit()
    Emit-NewProgress

    $cargoExitCode = [int]$process.ExitCode
    $stdout = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    [System.IO.File]::WriteAllText($StdoutPath, $stdout, $script:utf8NoBom)
    [System.IO.File]::WriteAllText($StderrPath, $stderr, $script:utf8NoBom)
    $process.Dispose()

    Add-LogLine "[$CaseLabel] [CARGO_EXIT_CODE=$cargoExitCode]"
    Add-LogText $StdoutPath
    Add-LogText $StderrPath

    $output = $stdout + [Environment]::NewLine + $stderr

    if ($cargoExitCode -ne 0) {
        Add-LogLine "[$CaseLabel] [FAIL] CARGO_EXIT_CODE=$cargoExitCode"
        exit $cargoExitCode
    }

    if ($output -match '(?im)^\s*test result:\s*FAILED\b' -or
        $output -match '(?im)^\s*test result:\s*ok\.\s+\d+\s+passed;\s+[1-9]\d*\s+failed;') {
        Add-LogLine "[$CaseLabel] [FAIL] RUST_TEST_FAILURE_MARKER_DETECTED"
        exit 96
    }

    $runMatches = [regex]::Matches($output, '(?m)^\s*running\s+(\d+)\s+tests?\s*$')
    if ($runMatches.Count -eq 0) {
        Add-LogLine "[$CaseLabel] [FAIL] TEST_RUN_COUNT_NOT_FOUND"
        exit 88
    }
    $runCount = [int]$runMatches[$runMatches.Count - 1].Groups[1].Value
    if (($ExpectedTests -gt 0 -and $runCount -ne $ExpectedTests) -or
        ($ExpectedTests -eq 0 -and $runCount -lt 1)) {
        Add-LogLine "[$CaseLabel] [FAIL] EXPECTED_TESTS=$ExpectedTests ACTUAL_TESTS=$runCount"
        exit 89
    }

    $summary = [regex]::Match($output, '(?m)^test result: ok\.\s+(\d+) passed;\s+(\d+) failed;\s+(\d+) ignored;')
    if (-not $summary.Success -or [int]$summary.Groups[2].Value -ne 0) {
        Add-LogLine "[$CaseLabel] [FAIL] TEST_SUMMARY_MISSING_OR_FAILED"
        exit 90
    }
    if ($ExpectedTests -gt 0 -and [int]$summary.Groups[1].Value -ne $ExpectedTests) {
        Add-LogLine "[$CaseLabel] [FAIL] EXPECTED_PASSED=$ExpectedTests ACTUAL_PASSED=$($summary.Groups[1].Value)"
        exit 91
    }

    if ($ExpectedSamples -gt 0) {
        if (-not (Test-Path -LiteralPath $ProgressPath)) {
            Add-LogLine "[$CaseLabel] [FAIL] SAMPLE_PROGRESS_FILE_MISSING"
            exit 92
        }
        $progressRows = @(Get-Content -LiteralPath $ProgressPath)
        if ($progressRows.Count -ne ($ExpectedSamples + 1)) {
            Add-LogLine "[$CaseLabel] [FAIL] EXPECTED_PROGRESS_ROWS=$($ExpectedSamples + 1) ACTUAL=$($progressRows.Count)"
            exit 93
        }
        for ($index = 0; $index -le $ExpectedSamples; $index++) {
            $parts = $progressRows[$index] -split '\|'
            if ($parts.Count -ne 3 -or [int]$parts[1] -ne $index -or [int]$parts[2] -ne $ExpectedSamples) {
                Add-LogLine "[$CaseLabel] [FAIL] INVALID_PROGRESS_ROW_INDEX=$index VALUE=$($progressRows[$index])"
                exit 94
            }
        }
        Add-LogLine "[$CaseLabel] [PROGRESS_VERIFIED] SAMPLES=$ExpectedSamples"
    }

    if (-not [string]::IsNullOrWhiteSpace($ResultPath)) {
        [System.IO.File]::WriteAllText($ResultPath, "PASS" + [Environment]::NewLine, $script:utf8NoBom)
    }
    Add-LogLine "[$CaseLabel] [RUNNER_RESULT=PASS]"
    exit 0
}
catch {
    Add-LogLine "[$CaseLabel] [FAIL] PROGRESS_RUNNER_ERROR $($_.Exception.Message)"
    exit 95
}
