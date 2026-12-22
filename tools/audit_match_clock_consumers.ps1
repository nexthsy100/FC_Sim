param(
    [Parameter(Mandatory = $true)][string]$ProjectRoot,
    [Parameter(Mandatory = $true)][string]$OutputFile
)

$ErrorActionPreference = "Stop"
$sourceRoot = Join-Path $ProjectRoot "vendor/open-football/src/core/src"
if (-not (Test-Path -LiteralPath $sourceRoot -PathType Container)) {
    throw "Open Football core source directory not found: $sourceRoot"
}

$patterns = @(
    "MATCH_TIME_INCREMENT_MS",
    "MATCH_CLOCK_STEP_MS",
    "PHYSICS_STEP_MS"
)
$files = @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -File -Filter "*.rs")
$hits = @(
    foreach ($file in $files) {
        Select-String -LiteralPath $file.FullName -Pattern $patterns |
            ForEach-Object {
                [PSCustomObject]@{
                    File = $_.Path.Substring($ProjectRoot.Length).TrimStart([char[]]@("\\", "/"))
                    Line = $_.LineNumber
                    Pattern = $_.Matches[0].Value
                    Text = $_.Line.Trim()
                }
            }
    }
)

$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add("MATCH CLOCK CONSUMER AUDIT")
$lines.Add("Generated: $(Get-Date -Format o)")
$lines.Add("SourceRoot: $sourceRoot")
$lines.Add("RustFilesScanned: $($files.Count)")
$lines.Add("Matches: $($hits.Count)")
$lines.Add("")
if ($hits.Count -eq 0) {
    $lines.Add("NO_MATCHES")
} else {
    foreach ($hit in $hits) {
        $lines.Add(("{0}:{1}: [{2}] {3}" -f $hit.File, $hit.Line, $hit.Pattern, $hit.Text))
    }
}
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllLines($OutputFile, $lines, $utf8NoBom)
Write-Host "[INFO] RUST_FILES_SCANNED=$($files.Count)"
Write-Host "[INFO] TIMING_CONSTANT_MATCHES=$($hits.Count)"
Write-Host "[INFO] AUDIT_LOG=$OutputFile"
