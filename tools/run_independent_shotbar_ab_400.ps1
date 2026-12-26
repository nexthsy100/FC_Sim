param(
    [Parameter(Mandatory = $true)]
    [string]$OutputPath
)

# Do not pipe Cargo stderr through PowerShell: native diagnostic lines can be
# promoted to ErrorRecords and abort/poison the pipeline on Windows PowerShell.
$ErrorActionPreference = "Stop"
$fullPath = [System.IO.Path]::GetFullPath($OutputPath)
$parent = [System.IO.Path]::GetDirectoryName($fullPath)
if (-not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}

$writer = New-Object System.IO.StreamWriter($fullPath, $false, [System.Text.UTF8Encoding]::new($false))
$stdoutPath = Join-Path ([System.IO.Path]::GetTempPath()) ("fc_sim_shotbar_stdout_" + [guid]::NewGuid().ToString("N") + ".txt")
$stderrPath = Join-Path ([System.IO.Path]::GetTempPath()) ("fc_sim_shotbar_stderr_" + [guid]::NewGuid().ToString("N") + ".txt")
$exitCode = 1

try {
    $cargoCommand = Get-Command "cargo.exe" -ErrorAction Stop
    $cargoPath = $cargoCommand.Source
    if ([string]::IsNullOrWhiteSpace($cargoPath)) {
        throw "Could not resolve cargo.exe path."
    }

    $repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
    $arguments = @(
        "test",
        "--quiet",
        "--release",
        "--manifest-path", "native/Cargo.toml",
        "--lib",
        "--",
        "--ignored",
        "--exact",
        "fc_sim_halftime_balance_ab::run_10_matches_shotbar_0820_vs_0920",
        "--nocapture",
        "--test-threads=1"
    )

    $writer.WriteLine("[RUNNER] CARGO_START")
    $writer.Flush()

    $process = Start-Process -FilePath $cargoPath -ArgumentList $arguments -WorkingDirectory $repoRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
    $exitCode = [int]$process.ExitCode

    $patterns = @(
        '^\[FC_SIM_PLAYER_SHOT\]',
        '^\[FC_SIM_SHOT_',
        '^\[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_(MATCH|SUMMARY)\]',
        '^test result:',
        '^error:',
        'error\[E[0-9]+\]',
        'panicked at',
        'FAILED',
        '^\s*-->',
        '^\s*=\s*(note|help|warning|error):'
    )

    foreach ($sourcePath in @($stdoutPath, $stderrPath)) {
        if (Test-Path -LiteralPath $sourcePath) {
            foreach ($line in [System.IO.File]::ReadLines($sourcePath)) {
                foreach ($pattern in $patterns) {
                    if ($line -match $pattern) {
                        $writer.WriteLine($line)
                        break
                    }
                }
            }
        }
    }

    $writer.WriteLine("[RUNNER] CARGO_EXIT_CODE=$exitCode")
}
catch {
    $writer.WriteLine("[RUNNER] POWERSHELL_RUNNER_ERROR: " + $_.Exception.ToString())
    $exitCode = 1
}
finally {
    $writer.Flush()
    $writer.Dispose()
    Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue
}

exit $exitCode
