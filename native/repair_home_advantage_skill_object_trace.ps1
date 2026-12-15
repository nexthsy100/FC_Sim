$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$vendorRoot = Join-Path $repoRoot "vendor\open-football"
$expected = "3e0766d26cab3bf959e1e5d5b5c2307ba545ed14"
$actual = (& git -C $vendorRoot rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0 -or $actual -ne $expected) {
    throw "Unexpected Open Football submodule commit: $actual"
}

$skillPath = Join-Path $vendorRoot "src\core\src\match\engine\player\strategies\shared\players\ops\skill\effective_skill.rs"
if (-not (Test-Path $skillPath)) { throw "Source file not found: $skillPath" }

$lf = [string][char]10
$crlf = ([string][char]13) + $lf
$source = [System.IO.File]::ReadAllText($skillPath).Replace($crlf, $lf)

$structStart = $source.IndexOf("pub struct SkillBands")
if ($structStart -lt 0) { throw "SkillBands definition not found." }
$structEnd = $source.IndexOf("impl SkillBands", $structStart)
if ($structEnd -lt 0) { throw "impl SkillBands boundary not found." }
$structText = $source.Substring($structStart, $structEnd - $structStart)
if (-not $structText.Contains("player_id: u32")) {
    throw "SkillBands.player_id field is missing; refusing to guess the source layout."
}
if (-not $structText.Contains("player_object_ptr: usize")) {
    throw "SkillBands.player_object_ptr field is missing; refusing to guess the source layout."
}

$pricedStart = $source.IndexOf("pub fn priced(")
if ($pricedStart -lt 0) { throw "SkillBands::priced() not found." }
$pricedEnd = $source.IndexOf("/// Effective skill for", $pricedStart)
if ($pricedEnd -lt 0) { throw "End of SkillBands::priced() not found." }
$pricedText = $source.Substring($pricedStart, $pricedEnd - $pricedStart)
$literalToken = "SkillBands {"
$literalStart = $pricedText.IndexOf($literalToken)
if ($literalStart -lt 0) { throw "SkillBands literal inside priced() not found." }

$afterOpen = $literalStart + $literalToken.Length
$checkLength = [Math]::Min(500, $pricedText.Length - $afterOpen)
$literalHead = $pricedText.Substring($afterOpen, $checkLength)

$hasId = $literalHead.Contains("player_id:")
$hasPtr = $literalHead.Contains("player_object_ptr:")
if ($hasId -and $hasPtr) {
    Write-Host "[HomeAdvantageSkillTraceRepair] Constructor fields already present; no change needed."
}
elseif ($hasId -or $hasPtr) {
    throw "Only one diagnostic constructor field is present. Inspect effective_skill.rs manually; no change made."
}
else {
    $insertAt = $pricedStart + $afterOpen
    $insert = $lf + "            player_id: player.id," + $lf + "            player_object_ptr: player as *const MatchPlayer as usize,"
    $source = $source.Insert($insertAt, $insert)
    [System.IO.File]::WriteAllText($skillPath, $source, [System.Text.UTF8Encoding]::new($false))
    Write-Host "[HomeAdvantageSkillTraceRepair] Added player_id and player_object_ptr to SkillBands::priced()."
}

$verify = [System.IO.File]::ReadAllText($skillPath).Replace($crlf, $lf)
$pricedStart = $verify.IndexOf("pub fn priced(")
$pricedEnd = $verify.IndexOf("/// Effective skill for", $pricedStart)
$pricedText = $verify.Substring($pricedStart, $pricedEnd - $pricedStart)
$literalStart = $pricedText.IndexOf("SkillBands {")
$verifyHead = $pricedText.Substring($literalStart, [Math]::Min(500, $pricedText.Length - ($literalStart + $literalToken.Length)))
if (-not $verifyHead.Contains("player_id: player.id,") -or
    -not $verifyHead.Contains("player_object_ptr: player as *const MatchPlayer as usize,")) {
    throw "Constructor verification failed."
}

Write-Host "[HomeAdvantageSkillTraceRepair] Verification passed."
Write-Host "[HomeAdvantageSkillTraceRepair] No gameplay values, multipliers, thresholds or decision logic changed."
Write-Host "[HomeAdvantageSkillTraceRepair] Next: inspect git diff --check and git diff before building."
