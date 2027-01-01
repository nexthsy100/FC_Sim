param(
    [Parameter(Mandatory = $true)][string]$ManifestPath,
    [Parameter(Mandatory = $true)][string]$Filter,
    [Parameter(Mandatory = $true)][string]$LogPath,
    [string]$ProgressPath = "",
    [Parameter(Mandatory = $true)][string]$StdoutPath,
    [Parameter(Mandatory = $true)][string]$StderrPath,
    [Parameter(Mandatory = $true)][string]$CaseLabel,
    [int]$ExpectedSamples = 0,
    [int]$ExpectedTests = 0,
    [int]$TestThreads = 1
)

$ErrorActionPreference = "Stop"
$script:lastProgressRow = 0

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
        if ($parts.Count -ne 3 -or $parts[1] -notmatch '^\d+
    }
}

try {
    foreach ($path in @($StdoutPath, $StderrPath, $ProgressPath)) {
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

    $arguments = 'test --manifest-path "{0}" --features match-logs --lib "{1}" -- --test-threads={2}' -f $ManifestPath, $Filter, $TestThreads
    $process = Start-Process -FilePath "cargo" -ArgumentList $arguments -WorkingDirectory (Get-Location).Path -PassThru -NoNewWindow -RedirectStandardOutput $StdoutPath -RedirectStandardError $StderrPath

    while ($true) {
        $process.Refresh()
        Emit-NewProgress
        if ($process.HasExited) {
            break
        }
        Start-Sleep -Milliseconds 200
    }
    $process.WaitForExit()
    Emit-NewProgress

    Add-LogText $StdoutPath
    Add-LogText $StderrPath

    $output = [System.IO.File]::ReadAllText($StdoutPath) + [Environment]::NewLine + [System.IO.File]::ReadAllText($StderrPath)

    if ($process.ExitCode -ne 0) {
        exit $process.ExitCode
    }

    $runMatches = [regex]::Matches($output, '(?m)^\s*running\s+(\d+)\s+tests?\s*$')
    if ($runMatches.Count -eq 0) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] TEST_RUN_COUNT_NOT_FOUND"
        exit 88
    }
    $runCount = [int]$runMatches[$runMatches.Count - 1].Groups[1].Value
    if (($ExpectedTests -gt 0 -and $runCount -ne $ExpectedTests) -or
        ($ExpectedTests -eq 0 -and $runCount -lt 1)) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_TESTS=$ExpectedTests ACTUAL_TESTS=$runCount"
        exit 89
    }

    $summary = [regex]::Match($output, '(?m)^test result: ok\.\s+(\d+) passed;\s+(\d+) failed;\s+(\d+) ignored;')
    if (-not $summary.Success -or [int]$summary.Groups[2].Value -ne 0) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] TEST_SUMMARY_MISSING_OR_FAILED"
        exit 90
    }
    if ($ExpectedTests -gt 0 -and [int]$summary.Groups[1].Value -ne $ExpectedTests) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_PASSED=$ExpectedTests ACTUAL_PASSED=$($summary.Groups[1].Value)"
        exit 91
    }

    if ($ExpectedSamples -gt 0) {
        if (-not (Test-Path -LiteralPath $ProgressPath)) {
            Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] SAMPLE_PROGRESS_FILE_MISSING"
            exit 92
        }
        $progressRows = @(Get-Content -LiteralPath $ProgressPath)
        if ($progressRows.Count -ne ($ExpectedSamples + 1)) {
            Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_PROGRESS_ROWS=$($ExpectedSamples + 1) ACTUAL=$($progressRows.Count)"
            exit 93
        }
        for ($index = 0; $index -le $ExpectedSamples; $index++) {
            $parts = $progressRows[$index] -split '\|'
            if ($parts.Count -ne 3 -or [int]$parts[1] -ne $index -or [int]$parts[2] -ne $ExpectedSamples) {
                Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] INVALID_PROGRESS_ROW_INDEX=$index VALUE=$($progressRows[$index])"
                exit 94
            }
        }
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [PROGRESS_VERIFIED] SAMPLES=$ExpectedSamples"
    }

    exit 0
}
catch {
    Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] PROGRESS_RUNNER_ERROR $($_.Exception.Message)"
    exit 95
}
 -or $parts[2] -notmatch '^\d+
    }
}

try {
    foreach ($path in @($StdoutPath, $StderrPath, $ProgressPath)) {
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

    $arguments = 'test --manifest-path "{0}" --features match-logs --lib "{1}" -- --test-threads={2}' -f $ManifestPath, $Filter, $TestThreads
    $process = Start-Process -FilePath "cargo" -ArgumentList $arguments -WorkingDirectory (Get-Location).Path -PassThru -NoNewWindow -RedirectStandardOutput $StdoutPath -RedirectStandardError $StderrPath

    while ($true) {
        $process.Refresh()
        Emit-NewProgress
        if ($process.HasExited) {
            break
        }
        Start-Sleep -Milliseconds 200
    }
    $process.WaitForExit()
    Emit-NewProgress

    Add-LogText $StdoutPath
    Add-LogText $StderrPath

    $output = [System.IO.File]::ReadAllText($StdoutPath) + [Environment]::NewLine + [System.IO.File]::ReadAllText($StderrPath)

    if ($process.ExitCode -ne 0) {
        exit $process.ExitCode
    }

    $runMatches = [regex]::Matches($output, '(?m)^\s*running\s+(\d+)\s+tests?\s*$')
    if ($runMatches.Count -eq 0) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] TEST_RUN_COUNT_NOT_FOUND"
        exit 88
    }
    $runCount = [int]$runMatches[$runMatches.Count - 1].Groups[1].Value
    if (($ExpectedTests -gt 0 -and $runCount -ne $ExpectedTests) -or
        ($ExpectedTests -eq 0 -and $runCount -lt 1)) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_TESTS=$ExpectedTests ACTUAL_TESTS=$runCount"
        exit 89
    }

    $summary = [regex]::Match($output, '(?m)^test result: ok\.\s+(\d+) passed;\s+(\d+) failed;\s+(\d+) ignored;')
    if (-not $summary.Success -or [int]$summary.Groups[2].Value -ne 0) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] TEST_SUMMARY_MISSING_OR_FAILED"
        exit 90
    }
    if ($ExpectedTests -gt 0 -and [int]$summary.Groups[1].Value -ne $ExpectedTests) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_PASSED=$ExpectedTests ACTUAL_PASSED=$($summary.Groups[1].Value)"
        exit 91
    }

    if ($ExpectedSamples -gt 0) {
        if (-not (Test-Path -LiteralPath $ProgressPath)) {
            Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] SAMPLE_PROGRESS_FILE_MISSING"
            exit 92
        }
        $progressRows = @(Get-Content -LiteralPath $ProgressPath)
        if ($progressRows.Count -ne ($ExpectedSamples + 1)) {
            Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_PROGRESS_ROWS=$($ExpectedSamples + 1) ACTUAL=$($progressRows.Count)"
            exit 93
        }
        for ($index = 0; $index -le $ExpectedSamples; $index++) {
            $parts = $progressRows[$index] -split '\|'
            if ($parts.Count -ne 3 -or [int]$parts[1] -ne $index -or [int]$parts[2] -ne $ExpectedSamples) {
                Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] INVALID_PROGRESS_ROW_INDEX=$index VALUE=$($progressRows[$index])"
                exit 94
            }
        }
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [PROGRESS_VERIFIED] SAMPLES=$ExpectedSamples"
    }

    exit 0
}
catch {
    Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] PROGRESS_RUNNER_ERROR $($_.Exception.Message)"
    exit 95
}
) {
            break
        }
        $script:lastProgressRow++
        if ([int]$parts[1] -gt 0) {
            $message = "[PROGRESS] {0}/{1}" -f $parts[1], $parts[2]
            Write-Host $message
            Add-Content -LiteralPath $LogPath -Value ("[{0}] {1}" -f $CaseLabel, $message)
        }
    }
}

try {
    foreach ($path in @($StdoutPath, $StderrPath, $ProgressPath)) {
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

    $arguments = 'test --manifest-path "{0}" --features match-logs --lib "{1}" -- --test-threads={2}' -f $ManifestPath, $Filter, $TestThreads
    $process = Start-Process -FilePath "cargo" -ArgumentList $arguments -WorkingDirectory (Get-Location).Path -PassThru -NoNewWindow -RedirectStandardOutput $StdoutPath -RedirectStandardError $StderrPath

    while ($true) {
        $process.Refresh()
        Emit-NewProgress
        if ($process.HasExited) {
            break
        }
        Start-Sleep -Milliseconds 200
    }
    $process.WaitForExit()
    Emit-NewProgress

    Add-LogText $StdoutPath
    Add-LogText $StderrPath

    $output = [System.IO.File]::ReadAllText($StdoutPath) + [Environment]::NewLine + [System.IO.File]::ReadAllText($StderrPath)

    if ($process.ExitCode -ne 0) {
        exit $process.ExitCode
    }

    $runMatches = [regex]::Matches($output, '(?m)^\s*running\s+(\d+)\s+tests?\s*$')
    if ($runMatches.Count -eq 0) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] TEST_RUN_COUNT_NOT_FOUND"
        exit 88
    }
    $runCount = [int]$runMatches[$runMatches.Count - 1].Groups[1].Value
    if (($ExpectedTests -gt 0 -and $runCount -ne $ExpectedTests) -or
        ($ExpectedTests -eq 0 -and $runCount -lt 1)) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_TESTS=$ExpectedTests ACTUAL_TESTS=$runCount"
        exit 89
    }

    $summary = [regex]::Match($output, '(?m)^test result: ok\.\s+(\d+) passed;\s+(\d+) failed;\s+(\d+) ignored;')
    if (-not $summary.Success -or [int]$summary.Groups[2].Value -ne 0) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] TEST_SUMMARY_MISSING_OR_FAILED"
        exit 90
    }
    if ($ExpectedTests -gt 0 -and [int]$summary.Groups[1].Value -ne $ExpectedTests) {
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_PASSED=$ExpectedTests ACTUAL_PASSED=$($summary.Groups[1].Value)"
        exit 91
    }

    if ($ExpectedSamples -gt 0) {
        if (-not (Test-Path -LiteralPath $ProgressPath)) {
            Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] SAMPLE_PROGRESS_FILE_MISSING"
            exit 92
        }
        $progressRows = @(Get-Content -LiteralPath $ProgressPath)
        if ($progressRows.Count -ne ($ExpectedSamples + 1)) {
            Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] EXPECTED_PROGRESS_ROWS=$($ExpectedSamples + 1) ACTUAL=$($progressRows.Count)"
            exit 93
        }
        for ($index = 0; $index -le $ExpectedSamples; $index++) {
            $parts = $progressRows[$index] -split '\|'
            if ($parts.Count -ne 3 -or [int]$parts[1] -ne $index -or [int]$parts[2] -ne $ExpectedSamples) {
                Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] INVALID_PROGRESS_ROW_INDEX=$index VALUE=$($progressRows[$index])"
                exit 94
            }
        }
        Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [PROGRESS_VERIFIED] SAMPLES=$ExpectedSamples"
    }

    exit 0
}
catch {
    Add-Content -LiteralPath $LogPath -Value "[$CaseLabel] [FAIL] PROGRESS_RUNNER_ERROR $($_.Exception.Message)"
    exit 95
}
