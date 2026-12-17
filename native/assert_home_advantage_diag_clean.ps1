$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$paths = @(
    "vendor/open-football/src/core/src/match/engine/flow/context/score_reaction.rs",
    "vendor/open-football/src/core/src/match/engine/engine/tick/shape.rs",
    "vendor/open-football/src/core/src/match/engine/teamplay/coach/stance.rs",
    "vendor/open-football/src/core/src/match/engine/officiating/referee.rs",
    "vendor/open-football/src/core/src/match/engine/engine/run/lifecycle.rs",
    "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/skill/effective_skill.rs",
    "vendor/open-football/src/core/src/match/engine/player/events/players.rs"
)
$git = Get-Command git -ErrorAction SilentlyContinue
if (-not $git) { throw "git 명령을 찾을 수 없습니다." }
Push-Location $repoRoot
try {
    & git rev-parse --verify HEAD *> $null
    if ($LASTEXITCODE -ne 0) { throw "Git HEAD를 확인할 수 없습니다." }
    & git diff --quiet HEAD -- $paths
    if ($LASTEXITCODE -eq 1) {
        Write-Host "[BLOCKED] 홈 어드밴티지 진단 패치 대상 소스가 HEAD와 다릅니다." -ForegroundColor Yellow
        & git status --short -- $paths
        Write-Host "위 파일의 변경 내용을 검토하기 전에는 자동 복원하거나 실험을 진행하지 않습니다."
        exit 2
    }
    if ($LASTEXITCODE -ne 0) { throw "git diff 검사 실패: exit=$LASTEXITCODE" }
    Write-Host "[PASS] 홈 어드밴티지 진단 패치 대상 7개 소스가 HEAD와 일치합니다."
    Write-Host "[PASS] 동일 조건 0.80 실험을 진행할 수 있습니다."
}
finally { Pop-Location }
