param(
    [Parameter(Mandatory = $true)]
    [string]$DllDirectory
)

$ErrorActionPreference = "Stop"

$resolvedDllDirectory = [System.IO.Path]::GetFullPath($DllDirectory)
if (-not (Test-Path -LiteralPath $resolvedDllDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $resolvedDllDirectory -Force | Out-Null
}

$config = @'
[configuration]
entry_symbol = "gdext_rust_init"
compatibility_minimum = "4.2"
reloadable = false

[libraries]
windows.debug.x86_64 = "res://dll/fc_sim_native_debug.dll"
windows.release.x86_64 = "res://dll/fc_sim_native.dll"
'@

$configPath = Join-Path $resolvedDllDirectory "fc_sim_native.gdextension"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($configPath, $config, $utf8NoBom)

if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    throw "GDExtension config was not created: $configPath"
}
if ((Get-Item -LiteralPath $configPath).Length -le 0) {
    throw "GDExtension config is empty: $configPath"
}
Write-Host "[INFO] GDEXTENSION_CONFIG=$configPath"
