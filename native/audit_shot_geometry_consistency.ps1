$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$seedFiles = @("shot_hold_components_seed01.txt","shot_hold_components_seed02.txt","shot_hold_components_seed03.txt")
$goalHalfWidth = 29.0
$angleReference = 1.31
$targetSizeWeight = 0.33
$geometryTolerance = 0.0015
$targetTolerance = 0.0020

function Get-Number([string]$Line,[string]$Name) {
    $m = [regex]::Match($Line,"(?:^|\s)$([regex]::Escape($Name))=(-?(?:\d+(?:\.\d*)?|\.\d+))(?=\s|$)")
    if (-not $m.Success) { throw "Missing numeric field '$Name'." }
    return [double]::Parse($m.Groups[1].Value,$culture)
}
function F([double]$v) { return $v.ToString("0.000000",$culture) }

$report = New-Object System.Collections.Generic.List[string]
$report.Add("FC_Sim Open Football Shot Geometry Consistency Audit")
$report.Add("Read-only audit. No engine source, attributes, appetite, or thresholds are changed.")
$report.Add("Expected: opening=abs(atan2(lateral+29,distance)-atan2(lateral-29,distance)); clarity=clamp(opening/1.31); target_size=pow(angle_clarity,0.33).")
$report.Add("")

$totalGeometry=0; $totalClarityBad=0; $totalTarget=0; $totalTargetBad=0
$openingErrorSum=0.0; $openingErrorMax=0.0; $clarityErrorSum=0.0; $clarityErrorMax=0.0
$targetErrorSum=0.0; $targetErrorMax=0.0

foreach ($file in $seedFiles) {
    $path=Join-Path $logRoot $file
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing diagnostic log: $path" }
    $raw=[System.IO.File]::ReadAllText($path)
    if ($raw -notmatch '(?m)^\[FC_Sim\]\[RunResult\] exit_code=0\s*$') { throw "$file did not finish successfully." }
    $holds=[regex]::Matches($raw,'(?m)^\[FC_Sim\]\[ForwardShotHoldTrace\].*angle_clarity_raw=.*visible_opening_rad=.*goal_distance=.*goal_lateral_offset=.*$')
    $opps=[regex]::Matches($raw,'(?m)^\[FC_Sim\]\[ForwardShotOpportunityTrace\].*urge_target_size=.*angle_clarity=.*$')
    if ($holds.Count -eq 0 -or $opps.Count -eq 0) { throw "$file is missing geometry or opportunity component traces." }

    $oSum=0.0; $oMax=0.0; $cSum=0.0; $cMax=0.0; $cBad=0
    foreach ($m in $holds) {
        $line=$m.Value
        $d=Get-Number $line "goal_distance"; $lat=Get-Number $line "goal_lateral_offset"
        $loggedOpening=Get-Number $line "visible_opening_rad"; $loggedClarity=Get-Number $line "angle_clarity_raw"
        if ($d -le 0) { throw "$file contains non-positive goal_distance." }
        $expectedOpening=[math]::Abs([math]::Atan2(($lat+$goalHalfWidth),$d)-[math]::Atan2(($lat-$goalHalfWidth),$d))
        $expectedClarity=[math]::Min(1.0,[math]::Max(0.0,$expectedOpening/$angleReference))
        $oe=[math]::Abs($loggedOpening-$expectedOpening); $ce=[math]::Abs($loggedClarity-$expectedClarity)
        $oSum+=$oe; $oMax=[math]::Max($oMax,$oe); $cSum+=$ce; $cMax=[math]::Max($cMax,$ce)
        if ($ce -gt $geometryTolerance) { $cBad++ }
    }
    $tSum=0.0; $tMax=0.0; $tBad=0
    foreach ($m in $opps) {
        $line=$m.Value
        $clarity=Get-Number $line "angle_clarity"; $target=Get-Number $line "urge_target_size"
        $expected=[math]::Pow([math]::Min(1.0,[math]::Max(0.0,$clarity)),$targetSizeWeight)
        $e=[math]::Abs($target-$expected); $tSum+=$e; $tMax=[math]::Max($tMax,$e)
        if ($e -gt $targetTolerance) { $tBad++ }
    }
    $totalGeometry+=$holds.Count; $totalClarityBad+=$cBad; $totalTarget+=$opps.Count; $totalTargetBad+=$tBad
    $openingErrorSum+=$oSum; $openingErrorMax=[math]::Max($openingErrorMax,$oMax)
    $clarityErrorSum+=$cSum; $clarityErrorMax=[math]::Max($clarityErrorMax,$cMax)
    $targetErrorSum+=$tSum; $targetErrorMax=[math]::Max($targetErrorMax,$tMax)
    $report.Add(("{0}: hold_samples={1} opening_mean_abs_error={2} opening_max_abs_error={3} clarity_mean_abs_error={4} clarity_max_abs_error={5} clarity_over_tolerance={6} opportunity_samples={7} target_mean_abs_error={8} target_max_abs_error={9} target_over_tolerance={10}" -f $file,$holds.Count,(F ($oSum/$holds.Count)),(F $oMax),(F ($cSum/$holds.Count)),(F $cMax),$cBad,$opps.Count,(F ($tSum/$opps.Count)),(F $tMax),$tBad))
}
$report.Add("")
$report.Add(("TOTAL_HOLD_GEOMETRY_SAMPLES={0}" -f $totalGeometry))
$report.Add(("OPENING_MEAN_ABS_ERROR={0}" -f (F ($openingErrorSum/[math]::Max(1,$totalGeometry)))))
$report.Add(("OPENING_MAX_ABS_ERROR={0}" -f (F $openingErrorMax)))
$report.Add(("ANGLE_CLARITY_MEAN_ABS_ERROR={0}" -f (F ($clarityErrorSum/[math]::Max(1,$totalGeometry)))))
$report.Add(("ANGLE_CLARITY_MAX_ABS_ERROR={0}" -f (F $clarityErrorMax)))
$report.Add(("ANGLE_CLARITY_OVER_TOLERANCE={0}" -f $totalClarityBad))
$report.Add(("TOTAL_OPPORTUNITY_TARGET_SAMPLES={0}" -f $totalTarget))
$report.Add(("TARGET_SIZE_MEAN_ABS_ERROR={0}" -f (F ($targetErrorSum/[math]::Max(1,$totalTarget)))))
$report.Add(("TARGET_SIZE_MAX_ABS_ERROR={0}" -f (F $targetErrorMax)))
$report.Add(("TARGET_SIZE_OVER_TOLERANCE={0}" -f $totalTargetBad))
if ($totalGeometry -eq 0 -or $totalTarget -eq 0) { throw "No auditable samples." }
if ($totalClarityBad -gt 0 -or $totalTargetBad -gt 0) { $report.Add("AUDIT=FAIL") } else { $report.Add("AUDIT=PASS") }
$outPath=Join-Path $logRoot "shot_geometry_consistency_audit.txt"
[System.IO.File]::WriteAllLines($outPath,$report,(New-Object System.Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Geometry consistency report: $outPath"
if ($totalClarityBad -gt 0 -or $totalTargetBad -gt 0) { exit 1 }
