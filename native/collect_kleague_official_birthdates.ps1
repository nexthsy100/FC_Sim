[CmdletBinding()]
param(
    [string]$RepoRoot = "",
    [int]$MaxRequests = 0,
    [int]$DelayMilliseconds = 600,
    [int]$TimeoutSeconds = 20
)
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $candidate = (Get-Location).Path
    while (-not [string]::IsNullOrWhiteSpace($candidate)) {
        if ((Test-Path -LiteralPath (Join-Path $candidate "project.godot")) -and (Test-Path -LiteralPath (Join-Path $candidate "data\k_league_2027\fm27_korea_league_players.csv"))) { $RepoRoot = $candidate; break }
        $parent = Split-Path -Parent $candidate
        if ($parent -eq $candidate) { break }
        $candidate = $parent
    }
}
if ([string]::IsNullOrWhiteSpace($RepoRoot)) { throw "Could not locate FC_Sim root. Pass -RepoRoot." }
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path
$sourcePath = Join-Path $RepoRoot "data\k_league_2027\fm27_korea_league_players.csv"
$logDir = Join-Path $RepoRoot "Log"
$resultPath = Join-Path $logDir "kleague_birthdate_official_profile_results.csv"
$summaryPath = Join-Path $logDir "kleague_birthdate_official_profile_results.txt"
if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) { throw "Master player CSV not found: $sourcePath" }
if ($DelayMilliseconds -lt 300) { throw "DelayMilliseconds must be at least 300." }

$players = @(Import-Csv -LiteralPath $sourcePath -Encoding UTF8)
if ($players.Count -ne 693) { throw "Expected 693 real-player rows; found $($players.Count). No output written." }
$todo = @($players | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.birth_date) -and -not [string]::IsNullOrWhiteSpace([string]$_.official_player_id) -and -not [string]::IsNullOrWhiteSpace([string]$_.official_profile_url) })
if ($MaxRequests -gt 0) { $todo = @($todo | Select-Object -First $MaxRequests) }

try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

function ConvertTo-PlainText([string]$Html) {
    $decoded = [Net.WebUtility]::HtmlDecode($Html)
    $plain = [regex]::Replace($decoded, '(?is)<script\b[^>]*>.*?</script>|<style\b[^>]*>.*?</style>', ' ')
    $plain = [regex]::Replace($plain, '(?s)<[^>]+>', ' ')
    return ([regex]::Replace($plain, '\s+', ' ')).Trim()
}
function Get-BirthDate([string]$PlainText) {
    $patterns = @(
        '(?is)(?:생년월일|Birth\s*Date)\s*[:：|]?\s*((?:19|20)\d{2})\s*[/.-]\s*(\d{1,2})\s*[/.-]\s*(\d{1,2})',
        '(?is)(?:생년월일|Birth\s*Date).{0,100}?((?:19|20)\d{2})\s*[/.-]\s*(\d{1,2})\s*[/.-]\s*(\d{1,2})'
    )
    foreach ($pattern in $patterns) {
        $found = [regex]::Matches($PlainText, $pattern)
        if ($found.Count -eq 1) {
            $m = $found[0]
            $year = [int]$m.Groups[1].Value; $month = [int]$m.Groups[2].Value; $day = [int]$m.Groups[3].Value
            if ($year -lt 1950 -or $year -gt (Get-Date).Year -or $month -lt 1 -or $month -gt 12 -or $day -lt 1 -or $day -gt 31) { return $null }
            try { return (Get-Date -Year $year -Month $month -Day $day -Hour 0 -Minute 0 -Second 0).ToString("yyyy-MM-dd") } catch { return $null }
        }
        if ($found.Count -gt 1) { return $null }
    }
    return $null
}

$results = New-Object System.Collections.Generic.List[object]
$index = 0
foreach ($p in $todo) {
    $index++; $playerId = ([string]$p.official_player_id).Trim(); $url = ([string]$p.official_profile_url).Trim()
    $status = "FETCH_ERROR"; $birthDate = ""; $httpStatus = ""; $note = ""
    try {
        $uri = [uri]$url
        $queryMatch = [regex]::Match($uri.Query, "(?:^\?|&)playerId=([^&]*)")
        $urlPlayerId = if ($queryMatch.Success) { [uri]::UnescapeDataString($queryMatch.Groups[1].Value.Replace("+", " ")) } else { "" }
        if ($uri.Host -ne "www.kleague.com" -or $uri.AbsolutePath -ne "/record/playerDetail.do" -or $urlPlayerId -ne $playerId) {
            $status = "PROFILE_ID_URL_MISMATCH"; $note = "URL host/path/playerId did not match official player ID."
        } else {
            $response = Invoke-WebRequest -Uri $url -Method Get -UseBasicParsing -TimeoutSec $TimeoutSeconds -Headers @{ "Accept-Language" = "ko-KR,ko;q=0.9,en;q=0.8" }
            $httpStatus = [string]$response.StatusCode
            $plain = ConvertTo-PlainText ([string]$response.Content)
            $birthDate = Get-BirthDate $plain
            if ($birthDate) { $status = "OFFICIAL_PROFILE_BIRTH_DATE_FOUND" } else { $status = "DATE_LABEL_OR_VALUE_NOT_UNAMBIGUOUS"; $note = "Official profile responded, but one unambiguous labeled birth date was not parsed." }
        }
    } catch {
        $exception = $_.Exception
        $responseProperty = $exception.PSObject.Properties["Response"]
        if ($null -ne $responseProperty -and $null -ne $responseProperty.Value) {
            $statusCodeProperty = $responseProperty.Value.PSObject.Properties["StatusCode"]
            if ($null -ne $statusCodeProperty -and $null -ne $statusCodeProperty.Value) {
                try { $httpStatus = [string][int]$statusCodeProperty.Value; $status = "HTTP_ERROR" }
                catch { $status = "FETCH_ERROR" }
            } else { $status = "FETCH_ERROR" }
        } else { $status = "FETCH_ERROR" }
        $note = $exception.Message
    }
    $results.Add([pscustomobject]@{
        player_id = [string]$p.player_id; player_name = [string]$p.name; korean_name = [string]$p.display_name_ko
        club_id = [string]$p.club_id; club_name = [string]$p.club_name; official_player_id = $playerId
        official_profile_url = $url; birth_date_found = $birthDate; collection_status = $status
        http_status = $httpStatus; source = "KLEAGUE_OFFICIAL_PLAYER_PROFILE"
        checked_at_utc = [datetime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ"); note = $note
    })
    Write-Progress -Activity "K League official birth-date collection" -Status ("{0}/{1}: {2} ({3})" -f $index, $todo.Count, $p.name, $status) -PercentComplete ([int](100 * $index / [Math]::Max(1, $todo.Count)))
    if ($index -lt $todo.Count) { Start-Sleep -Milliseconds $DelayMilliseconds }
}
Write-Progress -Activity "K League official birth-date collection" -Completed
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$results | Export-Csv -LiteralPath $resultPath -NoTypeInformation -Encoding UTF8
$foundCount = @($results | Where-Object { $_.collection_status -eq "OFFICIAL_PROFILE_BIRTH_DATE_FOUND" }).Count
$unparsed = @($results | Where-Object { $_.collection_status -eq "DATE_LABEL_OR_VALUE_NOT_UNAMBIGUOUS" }).Count
$httpErrors = @($results | Where-Object { $_.collection_status -eq "HTTP_ERROR" }).Count
$fetchErrors = @($results | Where-Object { $_.collection_status -eq "FETCH_ERROR" }).Count
$mismatches = @($results | Where-Object { $_.collection_status -eq "PROFILE_ID_URL_MISMATCH" }).Count
$lines = @(
    "FC_Sim K League Official Birth-Date Collection",
    "Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
    "Source: data/k_league_2027/fm27_korea_league_players.csv",
    "Authority: https://www.kleague.com/record/playerDetail.do?playerId={official_player_id}",
    "Mode: read-only; master CSV/runtime database/attributes/match logic were not modified.",
    "Request delay milliseconds: $DelayMilliseconds",
    "Requests attempted: $($results.Count)",
    "OFFICIAL_PROFILE_BIRTH_DATE_FOUND=$foundCount",
    "DATE_LABEL_OR_VALUE_NOT_UNAMBIGUOUS=$unparsed",
    "HTTP_ERROR=$httpErrors",
    "FETCH_ERROR=$fetchErrors",
    "PROFILE_ID_URL_MISMATCH=$mismatches",
    "RESULT_CSV=$resultPath",
    "AUDIT=" + $(if ($results.Count -eq $todo.Count) { "PASS" } else { "FAIL" })
)
Set-Content -LiteralPath $summaryPath -Value $lines -Encoding UTF8
Write-Host "Created: $resultPath"
Write-Host "Created: $summaryPath"
Write-Host ("Attempted={0}; found={1}; unparsed={2}; HTTP errors={3}; fetch errors={4}; ID mismatches={5}" -f $results.Count, $foundCount, $unparsed, $httpErrors, $fetchErrors, $mismatches)
Write-Host ("AUDIT=" + $(if ($results.Count -eq $todo.Count) { "PASS" } else { "FAIL" }))
