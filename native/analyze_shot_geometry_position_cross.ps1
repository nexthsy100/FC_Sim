$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$seedFiles = @("shot_hold_components_seed01.txt","shot_hold_components_seed02.txt","shot_hold_components_seed03.txt")
$bands = @(
    @{ name="under_48"; min=0.0; max=48.0 },
    @{ name="48_88"; min=48.0; max=88.0 },
    @{ name="88_132"; min=88.0; max=132.0 },
    @{ name="132_176"; min=132.0; max=176.0 },
    @{ name="176_240"; min=176.0; max=240.0 },
    @{ name="240_plus"; min=240.0; max=[double]::PositiveInfinity }
)
$fields = @("angle_clarity","lane","angle_quality","corridor","xg","spread","range_ease","max_appetite","min_threshold","max_gap")
$rows = New-Object System.Collections.Generic.List[object]
$report = New-Object System.Collections.Generic.List[string]
function Get-Mean([object[]]$Items,[string]$Field) {
    if ($Items.Count -eq 0) { return 0.0 }
    $sum=0.0
    foreach($item in $Items) { $sum += [double]$item.$Field }
    return $sum / $Items.Count
}
function Get-Correlation([object[]]$Items,[string]$FieldX,[string]$FieldY) {
    if ($Items.Count -lt 2) { return 0.0 }
    $mx=Get-Mean $Items $FieldX; $my=Get-Mean $Items $FieldY
    $cov=0.0; $vx=0.0; $vy=0.0
    foreach($item in $Items) {
        $dx=[double]$item.$FieldX-$mx; $dy=[double]$item.$FieldY-$my
        $cov += $dx*$dy; $vx += $dx*$dx; $vy += $dy*$dy
    }
    if($vx -le 0 -or $vy -le 0) { return 0.0 }
    return $cov/[math]::Sqrt($vx*$vy)
}
function F([double]$Value) { return $Value.ToString("0.0000",$culture) }

$report.Add("FC_Sim Shot Geometry and Position Cross Analysis")
$report.Add("Read-only analysis of existing sampled ForwardShotOpportunityTrace records.")
foreach($file in $seedFiles) {
    $path=Join-Path $logRoot $file
    if(-not(Test-Path -LiteralPath $path)) { throw "Missing diagnostic log: $path" }
    $raw=[IO.File]::ReadAllText($path)
    if($raw -notmatch '(?m)^\[FC_Sim\]\[RunResult\] exit_code=0\s*$') { throw "$file did not finish successfully." }
    $matches=[regex]::Matches($raw,'(?m)^\[FC_Sim\]\[ForwardShotOpportunityTrace\].*$')
    if($matches.Count -eq 0) { throw "$file has no opportunity traces." }
    foreach($match in $matches) {
        $v=@{}
        foreach($m in [regex]::Matches($match.Value,'([a-z_]+)=(-?(?:\d+(?:\.\d*)?|\.\d+))')) {
            $v[$m.Groups[1].Value]=[double]::Parse($m.Groups[2].Value,$culture)
        }
        foreach($field in $fields) { if(-not $v.ContainsKey($field)) { throw "$file missing $field." } }
        $tag=[regex]::Match($match.Value,'\btag=([A-Z0-9_]+)')
        $playerIdMatch=[regex]::Match($match.Value,'\bplayer_id=(\d+)')
        if(-not $tag.Success -or -not $playerIdMatch.Success) { throw "$file missing tag or player_id." }
        $row=[ordered]@{seed=$file; tag=$tag.Groups[1].Value; player_id=$playerIdMatch.Groups[1].Value; distance=$v.distance}
        foreach($field in $fields) { $row[$field]=$v[$field] }
        $rows.Add([pscustomobject]$row)
    }
}
$all=$rows.ToArray()
$report.Add(("TOTAL_TRACES={0}" -f $all.Count))
$report.Add("")
$report.Add("DISTANCE_GEOMETRY")
$report.Add("band,n,angle_clarity,lane,angle_quality,corridor,xg,spread,range_ease,mean_gap,angle_clarity_lt_050,lane_lt_020")
foreach($band in $bands) {
    $items=@($all | Where-Object {$_.distance -ge $band.min -and $_.distance -lt $band.max})
    if($items.Count -eq 0) { continue }
    $ac=@($items | Where-Object {$_.angle_clarity -lt 0.50}).Count
    $laneLow=@($items | Where-Object {$_.lane -lt 0.20}).Count
    $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11}" -f $band.name,$items.Count,
        (F (Get-Mean $items "angle_clarity")),(F (Get-Mean $items "lane")),
        (F (Get-Mean $items "angle_quality")),(F (Get-Mean $items "corridor")),
        (F (Get-Mean $items "xg")),(F (Get-Mean $items "spread")),
        (F (Get-Mean $items "range_ease")),(F (Get-Mean $items "max_gap")),$ac,$laneLow))
}
$report.Add("")
$report.Add("TAG_GEOMETRY")
$report.Add("tag,n,angle_clarity,lane,angle_quality,corridor,xg,spread,range_ease,mean_gap")
$tags=@($all | Group-Object tag | Sort-Object Name)
foreach($group in $tags) {
    $items=@($group.Group)
    $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9}" -f $group.Name,$items.Count,
        (F (Get-Mean $items "angle_clarity")),(F (Get-Mean $items "lane")),
        (F (Get-Mean $items "angle_quality")),(F (Get-Mean $items "corridor")),
        (F (Get-Mean $items "xg")),(F (Get-Mean $items "spread")),
        (F (Get-Mean $items "range_ease")),(F (Get-Mean $items "max_gap"))))
}
$report.Add("")
$report.Add("GEOMETRY_GAP_CORRELATION")
$report.Add("field,n,pearson_r_with_max_gap,mean")
foreach($field in @("angle_clarity","lane","angle_quality","corridor","xg","spread","range_ease")) {
    $report.Add(("{0},{1},{2},{3}" -f $field,$all.Count,
        (F (Get-Correlation $all $field "max_gap")),(F (Get-Mean $all $field))))
}
$report.Add("")
$report.Add("NOTES")
$report.Add("These are sampled opportunity aggregates, not every decision tick or causal estimates.")
$report.Add("Tag names describe decision context; small groups should not be over-interpreted.")
$report.Add("No match logic, attributes, thresholds, or player data were changed.")
$report.Add("ANALYSIS=PASS")
$outPath=Join-Path $logRoot "shot_geometry_position_cross_analysis.txt"
[IO.File]::WriteAllLines($outPath,$report,(New-Object Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host "Report: $outPath"
