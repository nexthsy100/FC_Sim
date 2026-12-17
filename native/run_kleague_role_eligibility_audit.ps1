[CmdletBinding()]
param(
    [string]$RepoRoot = "",
    [string]$OutputDirectory = ""
)
$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $scriptPath = $MyInvocation.MyCommand.Path
    if ([string]::IsNullOrWhiteSpace($scriptPath)) { throw "Unable to resolve the audit script path. Pass -RepoRoot explicitly." }
    $RepoRoot = Split-Path -Parent (Split-Path -Parent $scriptPath)
}
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) { $OutputDirectory = Join-Path $RepoRoot "Log" }
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$playerPath = Join-Path $RepoRoot "data\k_league_2027\runtime_players.json"
$teamPath = Join-Path $RepoRoot "data\k_league_2027\runtime_teams.json"
foreach ($path in @($playerPath, $teamPath)) { if (-not (Test-Path -LiteralPath $path)) { throw "Required database file not found: $path" } }
$playerDoc = Get-Content -LiteralPath $playerPath -Raw -Encoding UTF8 | ConvertFrom-Json
$teamDoc = Get-Content -LiteralPath $teamPath -Raw -Encoding UTF8 | ConvertFrom-Json
$players = @($playerDoc.players)
$teams = @($teamDoc.teams)
if ($players.Count -ne 698) { throw "Expected 698 runtime players, found $($players.Count)" }
if ($teams.Count -ne 29) { throw "Expected 29 runtime clubs, found $($teams.Count)" }

# Audit only: 4-4-2 is the current adapter fallback, not a claim about real club tactics.
$slots = @(
    [pscustomobject]@{ Slot="GK"; Group="GK"; Preferred=@("GK"); Related=@() },
    [pscustomobject]@{ Slot="DL"; Group="DF"; Preferred=@("DL"); Related=@("WBL") },
    [pscustomobject]@{ Slot="DCL"; Group="DF"; Preferred=@("DC"); Related=@() },
    [pscustomobject]@{ Slot="DCR"; Group="DF"; Preferred=@("DC"); Related=@() },
    [pscustomobject]@{ Slot="DR"; Group="DF"; Preferred=@("DR"); Related=@("WBR") },
    [pscustomobject]@{ Slot="ML"; Group="MF"; Preferred=@("ML"); Related=@("AML","WBL") },
    [pscustomobject]@{ Slot="MCL"; Group="MF"; Preferred=@("MC"); Related=@("DM","AMC") },
    [pscustomobject]@{ Slot="MCR"; Group="MF"; Preferred=@("MC"); Related=@("DM","AMC") },
    [pscustomobject]@{ Slot="MR"; Group="MF"; Preferred=@("MR"); Related=@("AMR","WBR") },
    [pscustomobject]@{ Slot="FL"; Group="FW"; Preferred=@("AML","ST"); Related=@("AMR","AMC") },
    [pscustomobject]@{ Slot="FR"; Group="FW"; Preferred=@("AMR","ST"); Related=@("AML","AMC") }
)
$results = [System.Collections.Generic.List[object]]::new()
$clubSummary = [System.Collections.Generic.List[object]]::new()
foreach ($team in ($teams | Sort-Object club_id)) {
    $roster = @($players | Where-Object { $_.club_id -eq $team.club_id })
    $usedIds = [System.Collections.Generic.HashSet[string]]::new()
    $clubRows = [System.Collections.Generic.List[object]]::new()
    foreach ($slot in $slots) {
        $candidates = foreach ($player in $roster) {
            $id = [string]$player.player_id
            if ($usedIds.Contains($id)) { continue }
            $roles = @($player.fm_positions)
            $score = 0
            $fit = "GROUP_FALLBACK"
            if (@($roles | Where-Object { $slot.Preferred -contains $_ }).Count -gt 0) { $score = 300; $fit = "PREFERRED_ROLE" }
            elseif (@($roles | Where-Object { $slot.Related -contains $_ }).Count -gt 0) { $score = 200; $fit = "RELATED_ROLE" }
            elseif ([string]$player.position -eq $slot.Group) { $score = 100; $fit = "GROUP_FALLBACK" }
            if ($score -gt 0) { [pscustomobject]@{ Player=$player; Score=$score; Fit=$fit } }
        }
        $chosen = @($candidates | Sort-Object @{Expression="Score";Descending=$true}, @{Expression={ [int]$_.Player.fm_ca };Descending=$true}, @{Expression={ [string]$_.Player.player_id };Descending=$false} | Select-Object -First 1)
        if ($chosen.Count -eq 0) {
            $clubRows.Add([pscustomobject]@{ club_id=$team.club_id; club_name=$team.name; slot=$slot.Slot; player_id=""; player_name=""; fm_positions=""; broad_position=""; fm_ca=""; fit="MISSING"; fit_score=0 })
            continue
        }
        $pick = $chosen[0]
        $player = $pick.Player
        [void]$usedIds.Add([string]$player.player_id)
        $clubRows.Add([pscustomobject]@{
            club_id=$team.club_id; club_name=$team.name; slot=$slot.Slot
            player_id=$player.player_id; player_name=$player.display_name_ko
            fm_positions=(@($player.fm_positions) -join ","); broad_position=$player.position
            fm_ca=$player.fm_ca; fit=$pick.Fit; fit_score=$pick.Score
        })
    }
    foreach ($row in $clubRows) { $results.Add($row) }
    $missing = @($clubRows | Where-Object { $_.fit -eq "MISSING" })
    $preferred = @($clubRows | Where-Object { $_.fit -eq "PREFERRED_ROLE" }).Count
    $related = @($clubRows | Where-Object { $_.fit -eq "RELATED_ROLE" }).Count
    $fallback = @($clubRows | Where-Object { $_.fit -eq "GROUP_FALLBACK" }).Count
    $status = "COMPLETE_ROLE_ELIGIBLE"
    if ($missing.Count -gt 0) { $status = "INCOMPLETE" }
    elseif ($fallback -gt 0) { $status = "COMPLETE_WITH_FALLBACK" }
    $clubSummary.Add([pscustomobject]@{
        club_id=$team.club_id; club_name=$team.name; roster_count=$roster.Count
        selected_count=($clubRows | Where-Object { $_.fit -ne "MISSING" }).Count
        missing_slots=(@($missing | ForEach-Object { $_.slot }) -join ",")
        preferred_role_count=$preferred; related_role_count=$related
        group_fallback_count=$fallback; status=$status
    })
}
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$detailPath = Join-Path $OutputDirectory "kleague_role_eligibility_detail_$stamp.csv"
$summaryPath = Join-Path $OutputDirectory "kleague_role_eligibility_summary_$stamp.csv"
$logPath = Join-Path $OutputDirectory "kleague_role_eligibility_audit_$stamp.txt"
$results | Export-Csv -LiteralPath $detailPath -NoTypeInformation -Encoding UTF8
$clubSummary | Export-Csv -LiteralPath $summaryPath -NoTypeInformation -Encoding UTF8
$complete = @($clubSummary | Where-Object { $_.selected_count -eq 11 }).Count
$strict = @($clubSummary | Where-Object { $_.status -eq "COMPLETE_ROLE_ELIGIBLE" }).Count
$fallback = @($clubSummary | Where-Object { $_.status -eq "COMPLETE_WITH_FALLBACK" }).Count
$incomplete = @($clubSummary | Where-Object { $_.status -eq "INCOMPLETE" }).Count
$duplicateCheck = @($results | Where-Object { $_.player_id -ne "" } | Group-Object club_id, player_id | Where-Object { $_.Count -gt 1 }).Count
$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add("[FC_SIM_KLEAGUE_ROLE_ELIGIBILITY_AUDIT]")
$lines.Add("players=" + $players.Count + " clubs=" + $teams.Count + " slots_per_club=11")
$lines.Add("complete_xi=" + $complete + " strict_role_eligible=" + $strict + " complete_with_group_fallback=" + $fallback + " incomplete=" + $incomplete + " duplicate_player_assignments=" + $duplicateCheck)
$lines.Add("detail_csv=" + $detailPath)
$lines.Add("summary_csv=" + $summaryPath)
foreach ($club in $clubSummary) {
    $lines.Add("[CLUB] id=" + $club.club_id + " name=" + $club.club_name + " selected=" + $club.selected_count + "/11 status=" + $club.status + " preferred=" + $club.preferred_role_count + " related=" + $club.related_role_count + " group_fallback=" + $club.group_fallback_count + " missing=" + $club.missing_slots)
}
$lines.Add("[FC_SIM_KLEAGUE_ROLE_ELIGIBILITY_AUDIT_END]")
$lines | Set-Content -LiteralPath $logPath -Encoding UTF8
$lines | ForEach-Object { Write-Output $_ }
if ($duplicateCheck -gt 0) { throw "Duplicate player assignment detected; see $logPath" }
if ($complete -ne 29) { Write-Warning "Not all 29 clubs produced an XI. Review missing slots and roster data before native integration."; exit 2 }
if ($strict -ne 29) { Write-Warning "Some clubs require broad-group fallback. This is an audit result, not proof of role-eligible XI selection." }
exit 0
