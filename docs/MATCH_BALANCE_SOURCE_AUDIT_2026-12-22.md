# 경기 밸런스 착수 감사 — 2026-12-22

- 작업 브랜치: `balance/match-balance`
- 기준 브랜치: `main`
- 감사 범위: Open Football 시간 진행, tick 구조, 이동/가속, 체력 처리, FC_Sim 라이브 경기 연결 경계
- 작업 유형: 소스 정적 감사 및 설계 문서화
- 경기 시뮬레이션: 실행하지 않음
- DLL 빌드: 실행하지 않음
- GitHub Actions: 실행하지 않음
- 경기 로직/수치 변경: 없음

## 1. 확인된 소스 기준

다음 파일을 `balance/match-balance`에서 직접 확인했다.

| 파일 | 확인한 기준 |
|---|---|
| `vendor/open-football/src/core/src/match/engine/flow/context/clock.rs` | `MATCH_TIME_INCREMENT_MS = 10`; 한 번의 clock increment가 엔진 경기 시계를 10ms 진행 |
| `vendor/open-football/src/core/src/match/engine/engine/tick/driver.rs` | Light Tick은 공 물리와 기존 속도 기반 선수 이동을 수행. Full Tick은 tick context, 공/선수 AI, 이벤트 dispatch를 수행 |
| `vendor/open-football/src/core/src/match/engine/engine/run/lifecycle.rs` | period runner가 tick budget 이내에서 엔진 시계를 진행. Full/Light Tick 교대. persistent session의 `advance(tick_budget)`가 bounded 진행 제공 |
| `vendor/open-football/src/core/src/match/engine/player/strategies/shared/states/exertion/movement_effort.rs` | 이동 effort ceiling, conditioned max speed, sprint ramp 및 acceleration/ agility 기반 가속·감속 budget 존재 |
| `vendor/open-football/src/core/src/match/engine/player/strategies/shared/states/exertion/condition.rs` | 체력 변화는 velocity 기반 75% + intensity 기반 25% 조합, 경기 진행도에 따른 fatigue/recovery 배율 포함 |
| `scripts/systems/fixture_match_runner.gd` | fixture별 live begin/advance/snapshot/finish adapter와 별도의 full-match `play_fixture` 경로가 함께 존재 |

## 2. 엔진 시간과 tick 구조

- `MATCH_TIME_INCREMENT_MS`는 10ms다.
- PeriodRunner는 각 iteration에서 `context.increment_time()`을 호출하고, 성공한 iteration을 tick budget에 산입한다.
- `tick_parity & 1 == 0`이면 Light Tick, 홀수이면 Full Tick을 호출한다. 따라서 정상 진행에서는 Light/Full이 번갈아 실행된다.
- Full Tick은 선수 AI 판단을 포함한다. Light Tick은 이전 AI tick에서 설정된 속도를 이용해 선수 이동을 계속 적분하고, 일반 선수 AI 재판단은 건너뛴다. 슈팅 중 골키퍼는 예외적으로 Light Tick에서도 반응한다.
- 결과적으로 10ms 엔진 시계 iteration마다 이동/공 진행이 발생하고, 일반 선수의 전체 AI 판단은 대략 두 iteration마다 실행되는 구조다.
- `advance(tick_budget)`의 budget은 실제 벽시계 시간이 아니라 엔진 period-clock iteration 수를 제한한다. 이 API만으로 하프당 실제 150초를 보장하지 않는다.

## 3. 이동과 체력 관련 감사 결과

- 이동은 effort tier에 따른 목표 속도 상한과 선수의 conditioned max speed를 사용한다.
- `sprint_ramp`는 현재 속도에서 원하는 속도로의 변화량을 가속/감속 budget으로 제한한다. 문서/주석에 명시된 ground acceleration 및 fatigue-aware skill 경로가 있다.
- 이 구조는 이동 속도에 경기 시간 압축 배율을 곱하는 방식과 다르며, 이번 작업에서도 이를 추가해서는 안 된다.
- 체력 변화는 velocity 기반 피로와 activity-intensity 기반 피로를 결합하며, 경기 진행도에 따라 fatigue/recovery 계수가 변한다.
- Light Tick에서 상태 타이머와 피로 곡선을 AI tick 기준으로 유지하려는 명시적 주석이 확인됐다. Light Tick마다 해당 타이머를 함께 증가시키면 기존 보정이 달라질 수 있다.
- 체력은 엔진 tick 및 match progress와 연결되어 있으므로, 경기 시계나 tick cadence를 바꾸면 체력 곡선에 영향이 생길 수 있다. 별도 측정 전 변경 금지.

## 4. 라이브 경기와 전체 경기 실행 경계

- `FixtureMatchRunner`는 `begin_live_fixture`, `advance_live_fixture`, `get_live_fixture_snapshot`, `finish_live_fixture`를 호출하는 incremental live adapter를 포함한다.
- 같은 클래스에 `play_fixture`의 `simulate_fixture_match_data` 전체 경기 실행 경로도 남아 있다.
- 이전에 확인한 실제 Native 통합 로그는 `play_fixture` 경로의 단일 전체 경기 실행 증거다. 그 결과만으로 incremental live API의 벽시계 진행, Godot 호출 주기, 하프별 150초 목표가 검증되었다고 볼 수 없다.
- `docs/LIVE_MATCH_RUNTIME_CONTRACT.md`에는 persistent session, bounded advance, snapshot 및 구현/검증 이력이 정리되어 있다. 해당 문서의 compile-check 성공은 실제 라이브 렌더링 또는 하프별 wall-clock 검증과 구분해야 한다.
- 라이브 renderer의 실제 호출 간격, tick budget 선택값, snapshot polling, 화면 보간/렌더 간격, 하프타임 및 추가시간의 실제 경과 시간은 이번 정적 감사만으로 확정하지 않았다.

## 5. 현재 확인된 항목과 미확인 항목

### 확인된 사실
1. 엔진 clock increment는 10ms.
2. Light/Full Tick이 교대로 실행된다.
3. Light Tick은 선수 이동과 공 진행을 계속 처리하며 일반 선수 AI 재판단은 생략한다.
4. Full Tick은 일반 선수 AI와 이벤트 처리를 포함한다.
5. bounded advance의 tick budget은 엔진 iteration 한도이지 wall-clock deadline이 아니다.
6. 이동/가속과 체력은 기존 Open Football 모델에 의해 계산된다.
7. FC_Sim에는 incremental live adapter와 전체 경기 실행 adapter가 별도로 존재한다.

### 추가 확인이 필요한 사항
1. Godot 라이브 화면이 실제로 `advance_live_fixture`를 어떤 주기와 budget으로 호출하는지.
2. 해당 호출 주기에서 45분 엔진 시계가 실제 150초에 도달하는지, 그리고 CPU 부하/프레임 변동에 따라 달라지는지.
3. 라이브 snapshot polling과 renderer가 엔진 advance를 막거나 누적시키는지.
4. 하프 종료, 추가시간, 하프타임, 후반 시작의 wall-clock 처리.
5. match progress 기반 체력 곡선과 condition payload의 실제 시작/종료 값 및 저장 주기.
6. Full Tick/Light Tick 실제 호출 수, 경기 중 선수 이동 거리/속도 및 AI 호출 횟수의 runtime 계측.
7. 팀 전술 및 선수별 role/instructions가 실제 라이브 세션에 전달되어 AI가 사용하는지. 현재 adapter는 tactics payload를 포함하지만 실제 native consumer 경로는 별도 확인 필요.
8. 패스·침투·압박·크로스·드리블의 조절 가능한 실제 source parameter와 설정 진입점.
9. GK rebound, tackle/block/interception deflection 및 possession recovery의 source-level 경계와 현재 진단 지표.

## 6. 다음 단계 권고

1. 먼저 live UI의 실제 호출 경로와 설정값을 정적 추적한다. 시뮬레이션 없이 GDScript/native 호출 연결만 확인한다.
2. 다음으로 경기 전술 payload가 native/Open Football 판단 지점까지 도달하는지 추적한다.
3. 그 다음 이미 존재하는 로그/진단 자료를 재사용해 공격·수비 밸런스 조정 지점을 매핑한다. Hold/Poise/Shot Bar 실험은 반복하지 않는다.
4. 시간 목표를 검증할 때는 별도 승인된 단일 대표 live fixture만 사용하고, 하프별 wall-clock, engine clock, tick 수, frame/snapshot 간격을 동시에 기록한다.
5. 소스 감사가 끝나기 전에는 tick budget, tick cadence, 물리, 체력, 선수 능력치, Hold threshold 또는 슈팅 확률을 변경하지 않는다.

## 7. 최초 정적 감사 기록

- 최초 감사는 소스 구조와 미확인 항목을 정리한 정적 분석이었다.
- 최초 감사 시점에는 Open Football 코드, GDScript 실행 로직, DLL, 선수 DB 및 경기 파라미터를 변경하지 않았다.
- 최초 감사 단계에서는 컴파일, Native 실행, 실제 경기, 리그 시뮬레이션을 수행하지 않았다.

## 8. 라이브 이동 속도와 경기 시계 분리 필요 — 2026-12-22

- Godot 라이브 호출은 실제 경과 100ms마다 Open Football tick 30개를 진행한다. Open Football tick은 10ms이므로 엔진 물리/경기 시계가 실시간 대비 3배 진행되는 것이 확인됐다.
- Open Football 수평 좌표는 1 unit = 0.125m이며, 엔진의 이동 적분 tick은 10ms 기준이다. Native 경기장 840 × 545 unit은 105m × 68.125m에 대응한다. Godot live renderer는 snapshot 좌표를 경기장 크기에 정규화해 표시하고 별도의 이동 배율은 곱하지 않는다.
- 기존 pace→max speed 범위는 pace 1에서 0.36 unit/tick(4.5m/s), pace 20에서 0.63 unit/tick(7.875m/s)이다. 이 속도 범위는 이번 감사에서 변경하지 않았다.
- 10 tick/100ms로 단순 변경하는 중간 패치를 검토했으나, 현재 엔진은 같은 tick으로 물리 이동과 45분 period clock을 함께 진행한다. 이를 1:1로 바꾸면 실제 전반이 45분 걸리므로 사용자의 목표인 실제 2분 30초 + 추가시간과 충돌한다.
- 중간 패치 commit d8cf45cf9d1bda3977cb8e7242cfc2bd523abdbb는 commit 9c6131b20777b6f97eacf717dc02e56159c254df에서 되돌렸다. 현재 브랜치의 3배 진행 코드는 아직 수정되지 않았으며, 중간 패치를 가져오거나 적용하지 말 것.
- 올바른 구현은 Open Football의 물리 경과 시간(선수/공의 실제 이동 거리)과 경기 표시/period clock(전반 45분을 실제 150초에 표시하고 추가시간은 별도)을 분리해야 한다. 단순 tick budget 변경 또는 선수 속도 수치의 일괄 배율 조정으로 해결하면 안 된다.
- 다음 작업은 engine clock, physics integration, period-end condition, stoppage-time accounting, AI/state timers가 어떤 시간 기준을 사용하는지 분류한 뒤 별도 clock 설계를 만드는 것이다. 이 설계가 끝날 때까지 movement constants, pace mapping, physics, DLL은 변경하지 않는다.
- 검증 제한: 위 내용은 정적 소스 분석이다. Godot 로컬 실행, 실제 라이브 경기, 하프별 wall-clock 검증은 수행하지 않았다. GitHub Actions도 실행하지 않았다.
