param(
    [Parameter(Mandatory = $true)]
    [string]$OutputPath
)

$ErrorActionPreference = "Continue"
$fullPath = [System.IO.Path]::GetFullPath($OutputPath)
$parent = [System.IO.Path]::GetDirectoryName($fullPath)
if (-not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}

$writer = New-Object System.IO.StreamWriter($fullPath, $false, [System.Text.UTF8Encoding]::new($false))
$exitCode = 1

try {
    & cargo test --quiet --release --manifest-path native/Cargo.toml --lib -- --ignored --exact fc_sim_halftime_balance_ab::run_10_matches_shotbar_0820_vs_0920 --nocapture --test-threads=1 2>&1 |
        ForEach-Object {
            $line = [string]$_
            if (
                $line -match '^\[FC_SIM_PLAYER_SHOT\]' -or
                $line -match '^\[FC_SIM_SHOT_' -or
                $line -match '^\[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_(MATCH|SUMMARY)\]' -or
                $line -match '^test result:' -or
                $line -match '^error:' -or
                $line -match 'error\[E[0-9]+\]' -or
                $line -match 'panicked at' -or
                $line -match 'FAILED' -or
                $line -match '^\s*-->' -or
                $line -match '^\s*=\s*(note|help|warning|error):'
            ) {
                $writer.WriteLine($line)
            }
        }
    $exitCode = $LASTEXITCODE
}
catch {
    $writer.WriteLine("POWERSHELL_RUNNER_ERROR: " + $_.Exception.Message)
    $exitCode = 1
}
finally {
    $writer.Flush()
    $writer.Dispose()
}

exit $exitCode
