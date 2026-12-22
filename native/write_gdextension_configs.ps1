param(
    [Parameter(Mandatory = $true)]
    [string]$DllDirectory
)

$ErrorActionPreference = "Stop"

$resolvedDllDirectory = [System.IO.Path]::GetFullPath($DllDirectory)
if (-not (Test-Path -LiteralPath $resolvedDllDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $resolvedDllDirectory -Force | Out-Null
}

$standardConfig = @'
[configuration]
entry_symbol = "gdextension_init"
compatibility_minimum = "4.2"
reloadable = false

[libraries]
windows.debug.x86_64 = "res://dll/fc_sim_native_debug.dll"
windows.release.x86_64 = "res://dll/fc_sim_native.dll"
'@

$season1Config = @'
[configuration]
entry_symbol = "gdextension_init"
compatibility_minimum = "4.2"
reloadable = false

[libraries]
windows.release.x86_64 = "res://dll/fc_sim_native_season1.dll"
'@

$standardPath = Join-Path $resolvedDllDirectory "fc_sim_native.gdextension"
$season1Path = Join-Path $resolvedDllDirectory "fc_sim_native_season1.gdextension"

Set-Content -LiteralPath $standardPath -Value $standardConfig -Encoding UTF8
Set-Content -LiteralPath $season1Path -Value $season1Config -Encoding UTF8

foreach ($path in @($standardPath, $season1Path)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "GDExtension config was not created: $path"
    }
    if ((Get-Item -LiteralPath $path).Length -le 0) {
        throw "GDExtension config is empty: $path"
    }
    Write-Host "[INFO] GDEXTENSION_CONFIG=$path"
}
