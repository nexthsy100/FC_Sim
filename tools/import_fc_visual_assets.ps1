[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$stage = "INIT"
$repoUrl = "https://github.com/nexthsy100/fc.git"
$projectRoot = Split-Path -Parent $PSScriptRoot
$logDir = Join-Path $projectRoot "Log"
$logPath = Join-Path $logDir "import_fc_visual_assets_latest.txt"
$tempRoot = Join-Path $env:TEMP ("fc_visual_assets_" + [guid]::NewGuid().ToString("N"))
$sourceRoot = Join-Path $tempRoot "fc"
$required = @(
    "assets\ui\GameStart\Gamestart_BG_01.png",
    "assets\ui\Sample\Sample_BG.png",
    "assets\ui\buttons\button_001.png",
    "assets\Image\Player\uniform_001.png",
    "assets\Image\Player\CreatePlayer_001.png",
    "assets\Image\Emblem\kleague_K00.png",
    "assets\Mesh\Object\FreeKick_Mannequin_01\FreeKick_Mannequin_01.fbx",
    "assets\Mesh\Object\FreeKick_Mannequin_01\FreeKick_Mannequin_01_Mat.tres",
    "assets\Mesh\Object\FreeKick_Mannequin_01\mesh_Default_albedo.png",
    "assets\Mesh\Object\FreeKick_Mannequin_01\mesh_Default_normal.png",
    "assets\Mesh\Object\FreeKick_Mannequin_01\mesh_Default_orm.png",
    "assets\match\pitch\pitch_topdown_68x105.png"
)

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
Start-Transcript -Path $logPath -Force | Out-Null
function Step([int]$percent, [string]$name) {
    $script:stage = $name
    Write-Host ("[{0}%] {1}" -f $percent, $name)
}
try {
    Step 5 "CHECK_PROJECT"
    if (-not (Test-Path (Join-Path $projectRoot "project.godot"))) { throw "project.godot not found at $projectRoot" }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "git command not found. Install Git for Windows and retry." }

    Step 15 "CLONE_FC_SOURCE"
    New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
    & git clone --depth 1 --filter=blob:none --sparse $repoUrl $sourceRoot
    if ($LASTEXITCODE -ne 0) { throw "git clone failed with exit code $LASTEXITCODE" }

    Step 30 "SELECT_COMPLETE_ASSET_TREE"
    Push-Location $sourceRoot
    try {
        # Copy the complete original graphics/resource tree, not selected subfolders.
        & git sparse-checkout set assets
        if ($LASTEXITCODE -ne 0) { throw "git sparse-checkout failed with exit code $LASTEXITCODE" }
    } finally { Pop-Location }

    Step 55 "COPY_COMPLETE_ASSETS"
    $source = Join-Path $sourceRoot "assets"
    $destination = Join-Path $projectRoot "assets"
    if (-not (Test-Path $source)) { throw "Source asset directory missing: $source" }
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    & robocopy $source $destination /E /COPY:DAT /R:2 /W:1 /NFL /NDL /NP
    $copyCode = $LASTEXITCODE
    if ($copyCode -ge 8) { throw "robocopy failed for complete assets tree with exit code $copyCode" }
    Write-Host ("  COPIED complete assets tree; robocopy_exit={0}" -f $copyCode)

    Step 85 "VERIFY_COMPLETE_ASSETS"
    foreach ($relative in $required) {
        $target = Join-Path $projectRoot $relative
        if (-not (Test-Path $target)) { throw "Required graphics resource missing after copy: $relative" }
        $item = Get-Item $target
        if ($item.Length -le 0) { throw "Required graphics resource is empty: $relative" }
        Write-Host ("  OK {0} ({1} bytes)" -f $relative, $item.Length)
    }
    $sourceAssetFiles = @(Get-ChildItem (Join-Path $sourceRoot "assets") -File -Recurse).Count
    $targetAssetFiles = @(Get-ChildItem (Join-Path $projectRoot "assets") -File -Recurse).Count
    if ($targetAssetFiles -lt $sourceAssetFiles) {
        throw "Asset copy incomplete: source_files=$sourceAssetFiles target_files=$targetAssetFiles"
    }
    $meshFiles = @(Get-ChildItem (Join-Path $projectRoot "assets\Mesh") -File -Recurse).Count
    $matchFiles = @(Get-ChildItem (Join-Path $projectRoot "assets\match") -File -Recurse).Count
    $uiImageCount = @(Get-ChildItem (Join-Path $projectRoot "assets\ui") -File -Recurse | Where-Object { $_.Extension -in @(".png", ".svg", ".webp") }).Count
    $emblemCount = @(Get-ChildItem (Join-Path $projectRoot "assets\Image\Emblem") -File -Filter "*.png").Count
    $playerImageCount = @(Get-ChildItem (Join-Path $projectRoot "assets\Image\Player") -File -Filter "*.png").Count
    if ($meshFiles -lt 1 -or $matchFiles -lt 1 -or $uiImageCount -lt 1 -or $emblemCount -lt 1 -or $playerImageCount -lt 1) {
        throw "One or more graphics asset groups are empty."
    }

    Step 100 "IMPORT_ASSETS_PASS"
    Write-Host ("RESULT: PASS; all_asset_files={0}; mesh_files={1}; match_files={2}; ui_images={3}; player_images={4}; emblem_png={5}" -f $targetAssetFiles, $meshFiles, $matchFiles, $uiImageCount, $playerImageCount, $emblemCount)
    exit 0
}
catch {
    $code = 1
    Write-Host ""
    Write-Host ("ERROR_STAGE: {0}" -f $stage) -ForegroundColor Red
    Write-Host ("EXIT_CODE: {0}" -f $code) -ForegroundColor Red
    Write-Host ("ERROR: {0}" -f $_.Exception.Message) -ForegroundColor Red
    Write-Host "LOG_TAIL:" -ForegroundColor Yellow
    try { Get-Content $logPath -Tail 25 | ForEach-Object { Write-Host $_ } } catch {}
    exit $code
}
finally {
    try { Stop-Transcript | Out-Null } catch {}
    if (Test-Path $tempRoot) { Remove-Item $tempRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
