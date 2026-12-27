param(
    [Parameter(Mandatory=$true)][string]$GodotExe,
    [Parameter(Mandatory=$true)][string]$ProjectPath,
    [Parameter(Mandatory=$true)][string]$EngineLog,
    [Parameter(Mandatory=$true)][string]$FirstHalfLog,
    [Parameter(Mandatory=$true)][string]$SecondHalfLog
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
foreach ($path in @($EngineLog, $SecondHalfLog)) { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force } }
if (-not (Test-Path -LiteralPath $FirstHalfLog)) { [System.IO.File]::WriteAllText($FirstHalfLog, "[FC_Sim] FIRST_HALF_CAPTURE`r`n[INFO] Written live; finalized at halftime.`r`n", $utf8) }
$arguments = @('--log-file', "`"$EngineLog`"", '--path', "`"$ProjectPath`"")
$process = Start-Process -FilePath $GodotExe -ArgumentList $arguments -WorkingDirectory $ProjectPath -PassThru
$phase = 'FIRST_HALF'; $reader = $null
try {
    while ($true) {
        if (($null -eq $reader) -and (Test-Path -LiteralPath $EngineLog)) {
            $stream = [System.IO.File]::Open($EngineLog, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8, $true)
        }
        if ($null -ne $reader) {
            while ($null -ne ($line = $reader.ReadLine())) {
                if ($line -match '\[FC_SIM_LOG_PHASE\] SECOND_HALF') {
                    $phase = 'SECOND_HALF'
                    if (-not (Test-Path -LiteralPath $SecondHalfLog)) { [System.IO.File]::WriteAllText($SecondHalfLog, "[FC_Sim] SECOND_HALF_CAPTURE`r`n[INFO] Written live; finalized at match end.`r`n", $utf8) }
                }
                if ($line -match '\[FC_SIM_LOG_PHASE\] HALF_TIME') { Add-Content -Encoding UTF8 -LiteralPath $FirstHalfLog -Value $line; $phase = 'HALF_TIME'; continue }
                if ($phase -eq 'SECOND_HALF') { Add-Content -Encoding UTF8 -LiteralPath $SecondHalfLog -Value $line } else { Add-Content -Encoding UTF8 -LiteralPath $FirstHalfLog -Value $line }
                if ($line -match '\[FC_SIM_LOG_PHASE\] MATCH_FINISHED') { Add-Content -Encoding UTF8 -LiteralPath $SecondHalfLog -Value '[FC_Sim] SECOND_HALF_CAPTURE_COMPLETE' }
            }
        }
        if ($process.HasExited) {
            if ($null -ne $reader) { while ($null -ne ($line = $reader.ReadLine())) { if ($line -match '\[FC_SIM_LOG_PHASE\] SECOND_HALF') { $phase='SECOND_HALF'; if (-not (Test-Path -LiteralPath $SecondHalfLog)) { [System.IO.File]::WriteAllText($SecondHalfLog, '[FC_Sim] SECOND_HALF_CAPTURE', $utf8) } }; if ($line -match '\[FC_SIM_LOG_PHASE\] HALF_TIME') { Add-Content -Encoding UTF8 -LiteralPath $FirstHalfLog -Value $line; $phase='HALF_TIME' } elseif ($phase -eq 'SECOND_HALF') { Add-Content -Encoding UTF8 -LiteralPath $SecondHalfLog -Value $line } else { Add-Content -Encoding UTF8 -LiteralPath $FirstHalfLog -Value $line } } }
            break
        }
        Start-Sleep -Milliseconds 200
    }
    $process.Refresh()
    if ($process.ExitCode -ne 0) { exit $process.ExitCode }
    if (-not (Select-String -LiteralPath $FirstHalfLog -Pattern '\[FC_SIM_LOG_PHASE\] HALF_TIME' -Quiet)) { Write-Error 'HALF_TIME marker missing'; exit 21 }
    if (-not (Test-Path -LiteralPath $SecondHalfLog)) { Write-Error 'Second-half log was not created'; exit 22 }
    if (-not (Select-String -LiteralPath $SecondHalfLog -Pattern '\[FC_SIM_LOG_PHASE\] MATCH_FINISHED' -Quiet)) { Write-Warning 'MATCH_FINISHED marker missing'; exit 23 }
    Write-Host '[100%] MATCH_LOGS_CAPTURED'; Write-Host "FIRST_HALF_LOG=$FirstHalfLog"; Write-Host "SECOND_HALF_LOG=$SecondHalfLog"; Write-Host "ENGINE_LOG=$EngineLog"
} finally { if ($null -ne $reader) { $reader.Dispose() } }