param(
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Continue'
Set-Location -LiteralPath $ProjectRoot
$logDir = Join-Path $ProjectRoot 'Log'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'transfer_loan_history_verify.txt'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Write-Log([string]$Message) {
    Write-Host $Message
    [System.IO.File]::AppendAllText($log, $Message + [Environment]::NewLine, $utf8)
}
function Show-Progress([int]$Percent, [string]$Status) {
    $Percent = [Math]::Min(100, [Math]::Max(0, $Percent))
    Write-Progress -Activity '이적·임대 기록 검증' -Status "$Percent% - $Status" -PercentComplete $Percent
    Write-Host ("[{0,3}%] {1}" -f $Percent, $Status) -ForegroundColor Cyan
}
function Invoke-CargoStage([int]$Index, [int]$Start, [int]$End, [string]$Title, [string]$Arguments) {
    Write-Log ''
    Write-Log "===== [$Index] $Title : START ====="
    Show-Progress $Start "$Title 시작"
    $commandLine = "cargo.exe $Arguments 2>&1"
    $lineCount = 0
    $lastPercent = $Start
    & $env:ComSpec /d /c $commandLine | ForEach-Object {
        $line = [string]$_
        Write-Log $line
        $lineCount++
        $cap = [Math]::Max($Start, $End - 2)
        $candidate = [Math]::Min($cap, $Start + [int]($lineCount / 3))
        if ($candidate -gt $lastPercent) {
            $lastPercent = $candidate
            Show-Progress $lastPercent "$Title - Cargo 출력 활동 기반 추정"
        }
    }
    $exitCode = $LASTEXITCODE
    if ($null -eq $exitCode) { throw "$Title : Cargo 종료 코드를 확인하지 못했습니다." }
    $exitCode = [int]$exitCode
    Write-Log "Cargo exit code: $exitCode"
    if ($exitCode -ne 0) {
        Write-Log "===== [$Index] FAIL (exit code $exitCode) ====="
        throw "$Title 실패 (종료 코드: $exitCode)"
    }
    Write-Log "===== [$Index] PASS ====="
    Show-Progress $End "$Title 완료"
}

[System.IO.File]::WriteAllText($log, "===== Transfer / Loan / Season History Verification =====" + [Environment]::NewLine, $utf8)
Write-Log "Project: $ProjectRoot"
Write-Log "Started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Log '기존 Open Football 이적·임대·시즌 기록 회귀 테스트만 실행합니다.'
Write-Log '경기 시뮬레이션 및 GitHub Actions는 실행하지 않습니다.'
Write-Log '진행률은 Cargo 출력 활동 기반 추정치이며, 성공 여부는 실제 종료 코드로 판정합니다.'

$tests = @(
    @{ Name = 'loan_lifecycle_consistency'; Filter = 'loan_lifecycle_consistency' },
    @{ Name = 'editor_and_market_journeys'; Filter = 'editor_and_market_journeys' },
    @{ Name = 'immediate_loan_back'; Filter = 'immediate_loan_back' },
    @{ Name = 'extending_the_active_contract'; Filter = 'extending_the_active_contract' },
    @{ Name = 'summer_window_transfer'; Filter = 'summer_window_transfer_carries_to_next_season_with_fee' },
    @{ Name = 'end_of_season_loan'; Filter = 'end_of_season_loan_with_zero_apps_carries_to_next_season' },
    @{ Name = 'repeated_season_snapshots'; Filter = 'multi_league_country_repeated_snapshots_keep_every_season_row' },
    @{ Name = 'intra_club_moves'; Filter = 'intra_club_move' },
    @{ Name = 'loan_return_history'; Filter = 'a_return_records' },
    @{ Name = 'loan_return_upsert'; Filter = 'a_later_return_to_the_same_parent_spell_upserts_the_event' }
)

try {
    Show-Progress 0 '초기화'
    $index = 1
    foreach ($test in $tests) {
        $start = [int](($index - 1) * 85 / $tests.Count)
        $end = [int]($index * 85 / $tests.Count)
        Invoke-CargoStage $index $start $end "Open Football 테스트: $($test.Name)" "test --manifest-path vendor/open-football/Cargo.toml -p core $($test.Filter)"
        $index++
    }
    Invoke-CargoStage 11 85 98 'FC_Sim 네이티브 통합 컴파일' 'check --manifest-path native/Cargo.toml'
    Write-Log 'RESULT: PASS'
    Show-Progress 100 '모든 이적·임대·시즌 기록 검증 성공'
    Write-Host ''
    Write-Host '검증 성공: 이적·임대·시즌 기록 테스트와 네이티브 컴파일이 모두 통과했습니다.' -ForegroundColor Green
    Write-Host "로그 파일: $log" -ForegroundColor Green
    exit 0
}
catch {
    Write-Log "RESULT: FAIL - $($_.Exception.Message)"
    Write-Progress -Activity '이적·임대 기록 검증' -Completed
    Write-Host ''
    Write-Host "검증 실패: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "로그 파일: $log" -ForegroundColor Yellow
    exit 1
}
