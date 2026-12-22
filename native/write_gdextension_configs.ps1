param(
    [Parameter(Mandatory = $true)]
    [string]$DllDirectory
)

$ErrorActionPreference = "Stop"

$resolvedDllDirectory = [System.IO.Path]::GetFullPath($DllDirectory)
if (-not (Test-Path -LiteralPath $resolvedDllDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $resolvedDllDirectory -Force | Out-Null
}

$releaseDllPath = Join-Path $resolvedDllDirectory "fc_sim_native.dll"
if (-not (Test-Path -LiteralPath $releaseDllPath -PathType Leaf)) {
    throw "Release DLL is missing; refusing to generate a configuration that cannot load it: $releaseDllPath"
}
if ((Get-Item -LiteralPath $releaseDllPath).Length -le 0) {
    throw "Release DLL is empty: $releaseDllPath"
}

$config = @'
[configuration]
entry_symbol = "gdext_rust_init"
compatibility_minimum = "4.2"
reloadable = false

[libraries]
; Reuse the same optimized Release DLL in the Godot editor and exported release builds.
; A separate Debug DLL is intentionally not required.
windows.debug.x86_64 = "./fc_sim_native.dll"
windows.release.x86_64 = "./fc_sim_native.dll"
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
$configText = [System.IO.File]::ReadAllText($configPath)
if ($configText -notmatch 'windows\.debug\.x86_64\s*=\s*"\./fc_sim_native\.dll"' -or
    $configText -notmatch 'windows\.release\.x86_64\s*=\s*"\./fc_sim_native\.dll"') {
    throw "Generated GDExtension config does not map both build modes to the Release DLL: $configPath"
}
Write-Host "[INFO] GDEXTENSION_CONFIG=$configPath"
Write-Host "[INFO] DEBUG_AND_RELEASE_LIBRARY=$releaseDllPath"
Write-Host "[INFO] DEBUG_DLL_REQUIRED=false"
