param(
    [string]$HomeTeam = "SUWON_BLUEWINGS",
    [string]$AwayTeam = "FC_SEOUL",
    [string]$MatchId = "keeper-state-check",
    [int]$Seed = 12345
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $projectRoot "native\target\release\open_football_standalone.exe"
$logDir = Join-Path $projectRoot "Log"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$finalPath = Join-Path $logDir "$MatchId.txt"
$rawOut = Join-Path $logDir "$MatchId.stdout.tmp"
$rawErr = Join-Path $logDir "$MatchId.stderr.tmp"

if (!(Test-Path -LiteralPath $exe)) {
    throw "Standalone executable not found: $exe"
}

$arguments = @($HomeTeam, $AwayTeam, $MatchId, "$Seed")
$process = Start-Process -FilePath $exe -ArgumentList $arguments -WorkingDirectory $projectRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $rawOut -RedirectStandardError $rawErr

# Thin only continuous diagnostic traces. Keep match events, summaries,
# errors, and all non-sampled diagnostic lines intact.
$intervals = @{
    "KeeperSetTrack" = 1000
    "KeeperShotStateTrack" = 1
    "KeeperShotTrack" = 1
    "DefensiveAssignmentDiag" = 250
    "DefensiveLineMotionDiag" = 250
    "DefenderStateOccupancyDiag" = 250
    "DefensiveShapeDiag" = 250
    "DefensiveTurnoverDiag" = 50
    "StandaloneDefenderChallengeDiag" = 50
    "DefensiveDuelSpellDiag" = 50
    "DefensiveAerialDiag" = 50
}
$counts = @{}
$writer = [System.IO.StreamWriter]::new($finalPath, $false, [System.Text.UTF8Encoding]::new($false))
try {
    foreach ($section in @(@("===== STDOUT =====", $rawOut), @("===== STDERR =====", $rawErr))) {
        $writer.WriteLine($section[0])
        if (!(Test-Path -LiteralPath $section[1])) { continue }
        foreach ($line in [System.IO.File]::ReadLines($section[1])) {
            $m = [regex]::Match($line, '\[FC_Sim\]\[([^\]]+)\]')
            if ($m.Success -and $intervals.ContainsKey($m.Groups[1].Value)) {
                $tag = $m.Groups[1].Value
                if (!$counts.ContainsKey($tag)) { $counts[$tag] = 0 }
                $counts[$tag]++
                $n = [int]$intervals[$tag]
                if ($counts[$tag] -ne 1 -and ($counts[$tag] % $n) -ne 0) { continue }
            }
            $writer.WriteLine($line)
        }
    }
    $writer.WriteLine("PROCESS_EXIT_CODE=$($process.ExitCode)")
}
finally {
    $writer.Dispose()
    Remove-Item -LiteralPath $rawOut, $rawErr -Force -ErrorAction SilentlyContinue
}

$sizeMB = [math]::Round((Get-Item -LiteralPath $finalPath).Length / 1MB, 2)
Write-Host "Log: $finalPath"
Write-Host "Size: $sizeMB MB"
Write-Host "KeeperSetTrack raw rows: $($counts['KeeperSetTrack']) (sample interval: 1000)"
Write-Host "Process exit code: $($process.ExitCode)"
if ($sizeMB -ge 10) {
    Write-Warning "Log is still 10 MB or larger; do not upload until reviewed."
}
if ($process.ExitCode -ne 0) {
    throw "Standalone match exited with code $($process.ExitCode)"
}
