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

## 9. 실시간 물리 시간과 표시 경기 시계 분리 — 구현 방향 확정

사용자 요구사항:
- 전반/후반은 각각 실제 경과 시간 150초로 진행한다.
- 추가시간은 해당 하프의 150초 이후에 별도로 진행한다.
- 선수와 공의 이동 거리는 실제 경과 시간 기준이어야 한다. 표시 경기 시계가 3배 빠르다는 이유로 선수 이동/가속/공 물리를 3배 빠르게 만들지 않는다.
- 선수의 pace 능력치와 이동 수치를 근거 없이 일괄 변경하지 않는다.

구현 목표:
1. **Physics time**: Open Football의 물리 적분 한 스텝을 실제 10ms로 취급한다. 선수 위치, 공 위치, 속도 및 가속/감속은 이 시간축을 따른다.
2. **Match/display time**: 라이브 경기의 기본 시간 압축은 실제 물리 시간 10ms당 표시 경기 시계 30ms로 진행한다. 따라서 표시 45분은 실제 150초에 도달한다.
3. **Stoppage time**: 정규 표시 시간 45분에 도달한 뒤 period stoppage ledger가 허용하는 추가시간을 표시 경기 시계 기준으로 진행한다. 실제 진행 시간은 같은 3:1 비율로 환산된다.
4. **Condition/fatigue**: 선수의 에너지 소모와 회복은 물리 시간축 기준이어야 한다. 표시 경기 시계가 3배 빠르다는 이유로 체력 소모까지 3배가 되지 않도록 시간 입력을 분리한다.
5. **AI와 내부 타이머**: 현재 `current_tick()`은 `total_match_time / 10`에서 파생되므로, 표시 경기 시계와 실제 물리 tick을 혼용하지 않도록 용도를 분류한다. 이동/접촉/반응/쿨다운/전술 평가/이벤트 시각/기록 시각/부상/교체/재시작/추가시간 각각이 어느 시간축을 사용해야 하는지 호출부까지 추적한 후 분리한다.
6. **호환성**: 전체 경기 `play_fixture`와 incremental live session이 동일한 Open Football 세션 로직을 사용하도록 한다. 라이브 화면에서만 별도 좌표 이동이나 보정 궤적을 만들지 않는다.

구현 순서:
- A. `current_tick`, `time.time`, `total_match_time`, `note_tick`, 각 tick 기반 만료 조건의 모든 소비처를 분류한다.
- B. 물리 경과 시간과 표시 경기 시계를 독립된 값으로 도입하고, period 종료/추가시간은 표시 경기 시계를 사용하도록 연결한다.
- C. 선수·공 물리 및 체력 입력은 실제 물리 시간만 사용하도록 연결한다.
- D. AI/전술/쿨다운 등 나머지 타이머는 동작 의미에 따라 시간축을 지정하고 기존 호출 빈도와 이벤트 순서를 보존한다.
- E. Godot 라이브 호출은 실제 100ms당 물리 10 tick을 목표로 하되, 누적 delta와 잔여 시간을 보존해 프레임 드랍 때도 시간을 버리지 않도록 한다.
- F. compile-only 검사 후, 사용자 승인 하에 단일 대표 라이브 fixture로 전반/후반 각각의 실제 150초, 추가시간, 선수 이동 거리(m), 최고/평균 속도(m/s), 체력 변화를 함께 확인한다.

금지 사항:
- 단순히 Godot tick budget만 30에서 10으로 바꾸지 않는다.
- `MATCH_TIME_INCREMENT_MS`만 10에서 30으로 바꾸지 않는다. 현재 `current_tick()`, tick 기반 AI/상태 타이머, `note_tick()` 및 체력/통계 누적이 함께 영향을 받으므로 단일 상수 변경은 시간축 분리가 아니다.
- 선수 능력치, pace→max-speed mapping, 가속/감속 상수, 볼 물리를 근거 없이 조정하지 않는다.
- 컴파일 확인만으로 실제 이동 속도 또는 하프별 벽시계 시간이 검증됐다고 표현하지 않는다.

현재 단계:
- 위 요구사항과 구현 불변조건을 문서화했다.
- 소스 변경 및 DLL 빌드는 아직 수행하지 않았다.
- 다음 구현 작업은 A단계의 시간 소비처 분류이며, 분류가 끝나기 전에는 시간 상수나 물리 적분을 변경하지 않는다.

## 10. 시간 소비처 A단계 분류 결과 (소스 확인)

기준 소스는 현재 브랜치의 Open Football 코드이며, 아래 분류는 실제 호출부를 확인한 정적 조사다.

### 10.1 단일 시계에 결합된 현재 구조
- `MatchContext::increment_time()`은 엔진 반복 1회마다 `MatchTime`과 `total_match_time`을 동일하게 10ms 증가시킨다.
- `current_tick()`은 `total_match_time / 10`으로 파생된다. 즉, 현재는 경기 시계 tick과 엔진/물리 tick이 같은 값이다.
- `PeriodRunner::advance()`는 반복 1회마다 `increment_time()`을 호출하고, 그 뒤 해당 tick의 데드타임/라이브 처리 여부를 결정한다. period 종료 역시 이 시계가 45분(+추가시간)에 도달하는지로 결정된다.
- `LiveMatchSnapshot.match_clock_ms`는 `context.total_match_time`을 직접 반환한다. 별도 시계를 추가하면 이 API의 의미를 명시적으로 유지해야 한다.

### 10.2 시간 소비처 분류
| 소비처 | 확인된 코드/동작 | 분리 시 기준 |
|---|---|---|
| 선수 이동·가속·감속 | Light Tick의 `move_to()`, Full Tick의 선수 업데이트 | **물리 시간**. 10ms 물리 step당 실제 거리 유지 |
| 공 이동·충돌·슛 궤적 | Light/Full Tick의 ball update 및 물리 처리 | **물리 시간**. 10ms 물리 step 유지 |
| 선수 AI/상태머신 | Full Tick에서 실행, Light Tick은 이동만 수행 | 물리 tick cadence 보존. AI 재평가를 임의로 3배 호출하지 않음 |
| 선수 체력·피로 | `ConditionProcessor::process`가 Full Tick의 선수 처리 경로에서 호출됨. 누적치는 tick 단위 | 별도 검증 필요. 실제 벽시계 운동량과 표시 경기 진행률을 각각 반영하도록 입력·누적 단위를 분리 |
| 경기 종료·하프 경계 | `increment_time()`의 `MatchTime` / period 길이 비교 | **표시 경기 시계** |
| 추가시간 산정 | `note_tick`의 PlayingTime tally, referee add-back, restart wait | 표시 경기 시계 단위로 환산하되, 물리 dead-ball 경과량과 중복 계상 금지 |
| 골 직후/교체 데드타임 | `dead_ball_until_ms`와 `total_match_time` 비교 | 표시 경기 시계. 실제 컷신 대기 시간을 별도 물리 적분으로 계산할지 정책 확정 필요 |
| 부상 치료/재개 대기 | `current_tick()` + `MATCH_TIME_INCREMENT_MS`로 만료 tick 계산 | 실제 치료/대기 시간을 유지할지, 표시 경기 시간으로 압축할지 이벤트별 결정 필요 |
| 전술·코치·교체·의료 타이머 | `context.time.time` 및 `total_match_time` 기반의 1~15분 타이머 | 표시 경기 시계. 호출 빈도는 물리 AI cadence 유지 |
| 최근 골/실점·어드밴티지·볼 phase | `current_tick()` 기반 tick 만료/최근성 | 각 창이 '실제 반응시간'인지 '경기 내 시간'인지 소유자별로 재분류 필요 |
| 통계·이벤트·리플레이 좌표 | `total_match_time` 타임스탬프 | 경기 리플레이/방송 타임라인은 표시 시계. 물리 분석 로그에는 물리 elapsed time 별도 보존 |
| closing-stage/경기 진행률 | `time.time`, `total_match_time` 기반 2/3 지점·분 단위 계산 | 표시 경기 시계 |
| 경기 기록 tally | `note_tick`에 10ms 전달 | 표시 경기 시계 단위로 환산 |

### 10.3 이번 조사에서 확인한 핵심 위험
1. `MATCH_TIME_INCREMENT_MS`는 단순 표시용 상수가 아니다. stoppage ledger, injury treatment, restart wait, tick-based windows 등 여러 계산이 이 값에 의존한다.
2. `current_tick()`을 물리 tick으로 바꾸기만 하면, 현재 `current_tick`을 쓰는 모든 쿨다운/최근성/상태 만료가 기존보다 3배 느려지거나 빨라지는 문제가 생긴다. 반대로 이를 경기 tick으로 유지하면 물리 시간 기준 이벤트가 3배 빨라진다.
3. `context.time.time`과 `total_match_time`은 현재 같은 시간축이지만 사용처가 다르다. period clock, match-global clock, tick index, physics elapsed를 각각 명시적인 타입/필드로 분리해야 한다.
4. Light Tick은 이동을 수행하지만 `in_state_time`과 피로 계산을 건드리지 않는다. 이 구분은 성능/밸런스 의도이므로 물리 step 수를 바꾸면서 Light/Full 비율이나 Full Tick 횟수를 임의로 바꾸면 안 된다.
5. 현재 condition/fatigue 모델은 velocity 기반 75% + activity intensity 25%이며, `match_progress`에 따라 후반 피로/회복 계수가 변한다. 따라서 물리 elapsed를 체력 공식에 단순 대입하거나 표시 진행률을 삭제하면 서로 다른 효과가 섞인다.
6. `note_tick`의 dead-ball tally는 경기의 추가시간을 결정하는 핵심이므로, 물리 10ms를 표시 30ms로 바꿀 때 dead-ball credit과 restart tally도 같은 비율로 변환해야 한다. 반면 실제 벽시계상 dead-ball duration은 10ms 그대로 별도 기록해야 한다.

### 10.4 안전한 구현 설계
- `physics_elapsed_ms`: 엔진 물리 step마다 +10ms. 선수/공 적분, 물리 기반 속도 측정, 물리 로그의 기준.
- `match_clock_elapsed_ms`: 물리 step마다 +30ms. `MatchTime`, period 종료, 경기 진행률, 방송/리플레이 타임스탬프의 기준.
- `physics_tick`: `physics_elapsed_ms / 10`. 실제 반응시간 기준의 tick window와 진단에 사용.
- `match_tick`: `match_clock_elapsed_ms / 10`. 경기 시간 기준으로 작성된 기존 쿨다운/타이머를 점진적으로 이관할 때 사용.
- `note_tick`은 두 시간값을 모두 받도록 변경한다. PlayingTime tally/referee add-back은 표시 경기 시계 기준, 실제 dead-ball elapsed는 물리 시계 기준으로 기록한다.
- `current_tick()`의 의미를 바꾸지 말고, 호출부를 명시적인 `physics_tick()` 또는 `match_tick()`으로 교체한 뒤 마지막에 기존 API를 제거한다.
- fatigue는 별도 검증 전까지 상수를 조정하지 않는다. 한 하프에서 (a) 이동 거리, (b) 속도 분포, (c) 피로 누적, (d) 표시 경기 진행률을 동시에 수집해 '물리 운동량'과 '90분 경기 피로 곡선'을 분리해서 확인한다.
- 라이브 스냅샷은 기존 `match_clock_ms` 의미를 유지하고, 필요한 경우 `physics_elapsed_ms`를 추가하되 기존 클라이언트 계약을 깨지 않는다.

### 10.5 다음 구현 게이트
현재는 A단계에서 핵심 시계·호출 경로를 분류했다. 아직 시간 필드, tick 변환, native ABI 또는 DLL은 수정하지 않았다.
다음 구현 전 추가로 확인할 사항:
- `MatchTime` 내부의 minute/period transition semantics와 state manager reset 지점.
- `ConditionContext` 생성부 및 condition processor 호출 cadence, match_progress 산출부.
- `current_tick()`를 참조하는 ball/player state의 모든 expiry field가 실제 시간인지 경기 시간인지.
- Native/GDExtension snapshot JSON의 필드 계약 및 Godot UI가 `match_clock_ms`를 소비하는 방식.

이 항목 확인 전에는 시간축 필드를 코드에 추가하지 않는다. 잘못된 분리는 단순 표시 오류가 아니라 경기 AI·피로·부상·추가시간을 동시에 변경할 수 있다.

## 11. 선수 상태 시간 및 피로 처리 상세 확인

추가로 `player/player.rs`, `player/strategies/processor.rs`, `player/state.rs`, `engine/tick/driver.rs`를 확인했다.

### 11.1 선수 상태머신
- Full Tick에서 `StateProcessor::process()`가 선수 상태 판단을 실행한다.
- `MatchPlayer::in_state_time`은 Light Tick에서는 증가하지 않는다. Full Tick 및 LOD skip 경로에서 증가한다.
- `in_state_time`은 초 단위가 아니라 상태 진입 후 처리된 AI tick 수다. 따라서 10ms 물리 tick과 30ms 표시 경기 tick을 분리하면 이 값의 실제 시간 의미는 물리 AI cadence에 고정된다.
- Light Tick은 선수의 기존 velocity로 `move_to()`를 실행하고 `in_state_time`을 증가시키지 않는다. 이 동작은 10ms 물리 적분의 일부이므로 유지한다.
- AI 상태 타임아웃의 숫자 자체를 3배/1/3배 조정하지 않는다. 먼저 각 상태의 기준 tick 수와 실제 wall-clock 지속시간을 계측한다.

### 11.2 체력 처리
- 일반 Full Tick 경로의 `StateProcessor::process()`에서 `ConditionContext`를 만들고 상태 handler의 `process_conditions()`를 호출한다.
- 멀리 떨어진 수동 상태 선수의 LOD 경로도 `lod_skip_update()`에서 별도로 `ConditionProcessor`를 실행한다. 따라서 피로 처리는 모든 선수에 대해 매번 동일한 Full Tick 수만큼 호출된다고 단정할 수 없다.
- `ConditionContext.match_progress`는 현재 `total_match_time / (2 * MATCH_HALF_TIME_MS)`로 계산된다. 시간 압축 후에도 이 값은 표시 경기 진행률을 사용해야 후반 피로 곡선이 45/90분 경기 구간에 맞게 유지된다.
- `ConditionProcessor`는 velocity 기반 부하 75%와 활동 강도 기반 부하 25%를 결합하고, stamina/fitness/환경/경기 진행률을 곱한다. 이는 단순히 1초마다 고정량을 차감하는 모델이 아니다.
- 그러므로 물리 tick을 10ms로 되돌리면 실제 벽시계당 ConditionProcessor 호출 횟수가 현재보다 줄어든다. 이 차이를 피로 계수로 보정할지는 별도 실측 결과가 있어야 하며, 지금은 계수 변경을 금지한다.

### 11.3 속도·거리 계산 검증 기준
- 이동 물리는 Open Football의 10ms tick을 그대로 유지한다. 매 tick 이동량과 실제 elapsed를 같이 측정해 m/s를 산출한다.
- 화면 좌표 단위 변환(필드 840×545 → 105m×68.125m)은 표시 계층에서 동일하게 적용한다.
- 선수 최고 속도는 순간 한 프레임의 좌표 차이로 계산하지 않는다. 물리 tick 기준 여러 샘플의 거리/시간으로 산출하고, 가속 구간과 최고 속도 구간을 분리한다.
- 100m 기록을 pace의 직접 치환값으로 쓰지 않는다. 100m 기록은 출발 반응·가속·최고 속도를 포함한 기록이고, 축구 선수의 지속 주행 속도와 동일하지 않다. Open Football의 기존 pace→max-speed 및 가속 모델을 우선 유지하고, 실제 런타임에서 거리/시간을 검증한다.

### 11.4 Native/Godot 계약
- Native `live_snapshot_json()`은 현재 `match_clock_ms`와 좌표·선수 상태를 JSON으로 전달한다.
- Rust `LiveMatchSnapshot.match_clock_ms`는 `context.total_match_time`에 연결돼 있다.
- 시간 분리 후 `match_clock_ms`는 표시 경기 시계로 유지해야 기존 UI/클라이언트 계약이 깨지지 않는다.
- 디버그 검증을 위해 `physics_elapsed_ms`를 추가할 수 있지만, 기존 `match_clock_ms`의 의미를 바꾸거나 화면에서 물리 시계를 경기 시계처럼 표시하지 않는다.

### 11.5 구현 전 결론
현재 확인된 구조에서는 선수/공 물리 tick을 실제 10ms로 유지하고 표시 경기 시계만 30ms씩 진행하는 것이 요구사항에 부합한다. 다만 기존 `current_tick()` 소비처 중 Ball/Player state 만료와 이벤트 시간 창을 아직 모두 분류하지 않았다.
따라서 다음 구현은 다음 순서로 제한한다.
1. `current_tick()` 전체 소비처와 Ball/Player tick-stamp의 의미를 추가 조사한다.
2. physics tick / match tick API를 추가하고, 상태·공 이벤트 타임스탬프의 기준을 명시한다.
3. period clock, stoppage ledger, replay/event timestamps 및 native snapshot을 표시 시계에 연결한다.
4. 실제 물리 elapsed와 movement integration을 10ms로 유지한다.
5. 단위 테스트로 시계 비율, period 종료, 추가시간, 상태 타이머, 물리 거리 변화를 각각 검증한다.

## 12. Ball 타임스탬프·재시작 타이머 추가 조사

확인 파일:
- `match/engine/ball/ball/mod.rs`
- `match/engine/ball/ball/tick.rs`
- `match/engine/ball/ball/restarts/awaited.rs`
- `match/engine/ball/ball/restarts/stall.rs`
- `match/engine/ball/ball/flight/motion.rs`
- `match/engine/ball/ball/flight/ballistics.rs`

확인 결과:
- Ball은 `current_tick_cached`, `last_touch_tick`, `last_release_tick`, `last_completed_pass_tick`, `last_shot_struck_tick`, `last_rebound_tick`, `last_giveaway_tick`, `census_shot_tick`, `throw_in_tick` 등 다수의 tick timestamp를 보유한다.
- Ball의 `update`와 `update_light` 양쪽에서 `begin_tick()`이 호출되고, `begin_tick()`은 `context.current_tick()`을 캐시한다.
- Ball의 claim cooldown, restart hold, ownership duration, pass/shot census timeout, stall detection 등은 tick 수로 계산된다.
- 재시작 구조에는 150 ticks=1.5초, 1000 ticks=10초, 500 ticks=5초 등 실제 시간으로 설명된 기준이 다수 존재한다.
- 볼 물리는 10ms tick에 맞춰 보정된 값이다. 예를 들어 `GRAVITY_PER_TICK = 9.81 * 0.01 * 0.01`이며 공의 drag/spin도 tick마다 한 번 적용된다.
- 따라서 물리 step을 10ms로 유지하는 경우 Ball의 물리·재시작·쿨다운 timestamp는 physics tick을 사용해야 한다. 표시 경기 tick으로 바꾸면 1초짜리 대기와 flight window가 실제 1/3초가 되는 등 규칙이 바뀐다.
- 반대로 period 종료, added-time, match-progress, replay/event timestamp는 match clock을 사용해야 한다.
- 같은 Ball 구조 안에서도 timestamp의 의미가 다를 수 있으므로 모든 tick field를 한 번에 치환하지 않는다.

### 12.1 다음 코드 변경을 위한 분류 규칙
- **Physics tick**: 물리 적분, ball/player collision, ball flight, ownership/cooldown, restart patience/hold, injury treatment처럼 실제 동작의 지속시간을 의미하는 tick.
- **Match tick / match ms**: period 진행, 경기 내 분(minute), 경기 종료, added-time ledger, 교체/전술/의료처럼 축구 경기 시계에 종속된 타이머, 결과/리플레이 이벤트의 경기 시각.
- **AI decision count**: Full Tick에서만 발생하는 상태 판단/전술 평가 횟수. 물리 tick과 구분해 기록하되, 호출 빈도는 실제 wall-clock과 함께 검증.
- **Diagnostics only**: 로그 샘플·census 카운터는 측정 단위(물리 tick 또는 경기 시각)를 필드명/로그에 명시한다.

### 12.2 구현 안전장치
- `current_tick()`을 match tick으로 재정의하는 방식은 금지한다. 기존 Ball timestamp가 physics tick을 전제로 하므로 기존 의미를 유지하거나 명시적으로 이름을 바꾼다.
- `MATCH_TIME_INCREMENT_MS`를 30으로 변경하는 방식도 금지한다. 현재 이 상수는 실제 10ms 물리 단위와 여러 tick 환산의 기준으로 쓰인다.
- 우선 `physics_tick`을 엔진 loop iteration에서 직접 증가시키고, `match_clock_ms`만 별도로 30ms 증가시키는 설계를 유지한다. 이후 match-time timer만 명시적으로 match clock을 읽도록 옮긴다.
- Ball의 timestamp 전체를 한 번에 변환하는 대신, 호출부와 만료 조건을 함께 바꾸고 회귀 테스트를 작성한다.

## 13. 중요 정정 — 사용자 요구에 맞는 경기 시계 압축률은 18:1

앞선 9~12절에서 예시로 사용한 **물리 10ms당 경기 시계 30ms(3:1)**는 사용자의 실제 경기 시간 요구를 충족하지 못한다. 이 비율은 전·후반을 각각 실제 15분으로 만들 뿐이며, 사용자가 지정한 실제 2분 30초와 다르다. 이 문서의 이전 3:1 예시는 폐기한다.

정확한 계산:
- 한 하프의 표시 경기 시간: 45분 = 2,700,000ms
- 한 하프의 실제 진행 시간: 2분 30초 = 150,000ms
- 압축률: 2,700,000 / 150,000 = **18**
- 물리 적분: 엔진 1 tick = 실제 10ms
- 따라서 엔진 물리 tick 1회마다 표시 경기 시계는 **180ms** 진행해야 한다.
- 150초 동안 10ms 물리 tick을 15,000회 수행하면 표시 경기 시계는 2,700,000ms(45분)에 도달한다.
- Godot 호출 기준으로는 실제 100ms당 물리 tick 10회가 목표다. 현재처럼 30회를 호출하면 실제 이동이 3배 빨라지므로 반드시 수정 대상이다.

### 13.1 올바른 두 시간축
| 항목 | 증가량 | 용도 |
|---|---:|---|
| physics_elapsed_ms | 매 엔진 tick +10ms | 선수·공 이동, 충돌, 물리 기반 쿨다운 |
| match_clock_elapsed_ms | 매 엔진 tick +180ms | 45분 표시, period 종료, 경기 진행률, 추가시간 |
| physics_tick | 매 엔진 tick +1 | 물리 및 실제 지속시간 기반 tick |
| match_tick | 매 엔진 tick +18 | 경기 시간 기반 최근성/타이머가 필요할 때만 사용 |

### 13.2 정정된 구현 요구
1. `MATCH_TIME_INCREMENT_MS`를 물리 단위와 경기 시계 단위로 분리한다. 기존 10ms 상수는 물리 적분과 physics tick 변환에 남긴다.
2. `MatchTime`, `total_match_time`, period 종료, 표시/이벤트 경기 시각은 매 물리 tick마다 180ms 증가한다.
3. Ball의 `current_tick_cached` 및 물리/재시작 timestamp는 physics tick을 사용한다.
4. 경기 내 분(minute)에 종속된 최근성·전술·추가시간 계산은 match clock/tick을 사용한다. 어떤 timestamp가 어느 시간축인지 소비처별로 명시한다.
5. `note_tick` 및 referee stoppage credit은 표시 경기 시간 180ms를 기록한다. 물리 dead-ball elapsed는 별도 10ms 단위로 진단한다.
6. Godot 라이브 호출은 실제 100ms당 10 physical ticks를 목표로 하고, delta accumulator의 잔여 시간을 보존한다.
7. 전·후반 각각 실제 150초가 지나야 기본 45분 경계에 도달한다. 추가시간은 45분 경계 이후 표시 경기 시계 기준으로 별도 진행한다.
8. 이동 거리/속도 및 체력은 실제 물리 시간 기준으로 검증한다. 100m 기록은 선수 능력치에 직접 대입하지 않는다.

### 13.3 검증 계산(코드 변경 전 고정)
- 100ms 실제 시간: 10 physics ticks × 10ms = 100ms physical elapsed.
- 같은 구간 표시 경기 시계: 10 × 180ms = 1,800ms.
- 150,000ms 실제 시간: 15,000 physics ticks × 180ms = 2,700,000ms = 45:00.
- 추가시간 3분(표시): 180,000 / 18 = 실제 10,000ms.
- 선수 100m 이동 시간은 좌표 거리 / 실제 physics elapsed로 측정한다. 표시 경기 시계로 나누지 않는다.

이 정정은 이전 절의 3:1 비율을 대체한다. 현재까지 소스 변경은 없으며, 아직 코드/DLL/런타임 검증을 하지 않았다.

## 14. 실제 코드 변경 직전 호출 경로 확인

이번 단계에서 `clock.rs`, `match_context.rs`, `ball/ball/tick.rs`, `ball/ball/mod.rs`, `ball/restarts/awaited.rs`, `ball/restarts/stall.rs`, `engine/run/lifecycle.rs`, `scripts/screens/match_start.gd`의 실제 구현을 다시 대조했다.

### 14.1 변경 가능한 최소 구조
- `MatchContext.total_match_time`은 lifecycle의 데드볼 컷신, 위치 기록, 교체 시각, 경기 분(minute), period 종료에 사용되므로 표시 경기 시계로 유지한다.
- `MatchContext.time.time`도 period 경계 및 `closing_stage()`에서 사용되므로 표시 경기 시계로 유지한다.
- 현재 `current_tick()`은 `total_match_time / 10`이라 Ball의 timestamp도 경기 시계 tick에 묶여 있다. 이를 물리 tick으로 바꾸려면 `physics_elapsed_ms`를 추가하고 `current_tick()`이 물리 tick을 반환하도록 해야 한다.
- `match_tick()`을 별도로 추가해 경기 시계에 종속된 최근성(예: goal/concede window)과 경기 분(minute) 기반 계산이 사용할 수 있도록 한다.
- Ball은 `current_tick_cached`를 물리 tick으로 유지하고, `current_match_tick_cached`를 추가해야 한다. 확인된 경기 분 기반 소비처 `minute_from_ticks()`는 후자를 사용한다.
- Ball의 shot census timeout은 물리 경과시간 기반이므로 물리 tick을 유지한다.
- `record_plans()`와 `plans_as_read()`의 tick latency는 AI/전술 반응 지연이므로 물리 tick을 사용한다.
- `last_goal_tick` 및 `last_conceded_tick` 설명은 '경기 시간 약 1분'을 명시하므로 match tick으로 옮긴다.

### 14.2 엔진 loop의 시간 증가 위치
- `PeriodRunner::advance()`의 while 조건에서 `context.increment_time()`이 매 engine iteration마다 실행된다.
- `run_dead_time()`은 `total_match_time`을 비교해 컷신을 진행하고, 해당 iteration의 dead-time tally를 기록한다.
- live 경로도 매 iteration에 `note_tick()`을 한 번 기록한다.
- 따라서 clock increment를 180ms로 변경하면 period clock 및 stoppage ledger가 모두 18:1 비율로 진행한다. 별도의 Godot 표시 시계 보정은 추가하지 않는다.
- 반면 Godot `_process()`는 100ms 누적 시 현재 30 engine ticks를 실행한다. 실제 물리 시간 기준으로는 100ms당 **10 ticks**로 변경해야 한다. delta accumulator의 잔여 시간은 보존해야 한다.

### 14.3 실제 코드 수정 순서
1. clock 상수를 `PHYSICS_TICK_MS=10`, `MATCH_CLOCK_INCREMENT_MS=180`으로 분리하고, `MatchContext.physics_elapsed_ms`를 추가한다.
2. `increment_time()`에서 물리 elapsed는 10ms, `MatchTime`/ `total_match_time`은 180ms 증가시킨다. `note_tick()`, `note_restart_wait()`, referee add-back은 경기 시계 180ms를 누적한다.
3. `current_tick()`은 물리 tick, `match_tick()`은 표시 경기 tick으로 명시한다. goal/concede windows는 match tick을 사용한다.
4. Ball에 물리 tick과 경기 tick cache를 모두 저장한다. 모든 Ball timestamp/cooldown/restart/flight timeout은 물리 tick, minute-based census만 경기 tick으로 사용한다.
5. `MatchContext`에서 current_tick을 사용하는 다른 호출부를 전수 확인해 physics/match 용도를 명시한다.
6. Godot live budget은 100ms당 10 physical ticks로 변경하고, 누적 delta를 소모한 양만큼 차감한다.
7. 테스트: (a) 15,000 physics ticks → 150,000ms physical / 2,700,000ms match, (b) ball restart/cooldown이 실제 초 기준으로 유지, (c) stoppage ledger와 period boundary가 18:1, (d) halftime/reset에서 physics elapsed와 match elapsed 누적 정책이 일관됨을 확인한다.

### 14.4 아직 남은 확인/검증
- 위 구조는 현재 확인된 호출 경로에서 도출한 패치 설계다. `current_tick()`를 사용하는 모든 하위 모듈의 소비처 전수 확인은 아직 끝나지 않았다.
- 특히 psychology/psychological lapse, injury treatment, state timeout, player memory 및 tactical windows의 timestamp 의미를 더 확인해야 한다.
- 아직 source code, native ABI, Godot script, DLL은 수정하지 않았다. 따라서 18:1 시간 분리 구현은 완료되지 않았다.

## 15. 피로 누적 cadence 및 경기 중 데드타임 경계 추가 확인

추가 확인 파일:
- `player/strategies/shared/states/exertion/condition.rs`
- `engine/tick/driver.rs`
- `engine/run/lifecycle.rs`
- `flow/context/match_context.rs`
- `ball/ball/tick.rs`
- `ball/ball/mod.rs`
- `scripts/systems/fixture_match_runner.gd`

### 15.1 체력 계산은 물리 tick마다 실행되는 구조가 아님
- Light Tick은 선수 위치를 기존 velocity로 적분하지만 `in_state_time`과 ConditionProcessor를 실행하지 않는다.
- Full Tick의 선수 처리와 LOD skip 경로에서 ConditionProcessor가 실행된다. 따라서 피로 누적 호출 cadence는 10ms physics tick 수가 아니라 Full AI 처리 횟수 및 LOD 분기와 연결된다.
- ConditionProcessor는 velocity 기반 부하 75%와 activity intensity 기반 부하 25%를 합산하고, 각 처리 호출마다 fractional accumulator를 갱신한다.
- `match_progress`는 표시 경기 진행률로 유지해야 45/90분 피로 곡선이 경기 시계와 일치한다.
- 시간 분리 후에도 Full/Light cadence를 보존하면 피로 계산 호출 수는 기존과 같아진다. 다만 각 호출 사이의 실제 경과시간이 달라지므로, 현재 fatigue rate가 'AI 처리 1회당 변화량'인지 '실제 시간당 변화량'인지 별도 계측 없이는 확정할 수 없다.
- 그러므로 ConditionProcessor 계수나 호출 빈도는 이번 변경에서 수정하지 않는다. runtime 계측을 통해 150초 하프 동안의 이동거리, Full Tick 수, 피로 변화량을 함께 확인해야 한다.

### 15.2 데드타임은 물리 적분과 별도 경계가 있음
- `MatchContext.dead_ball_until_ms`는 `total_match_time`과 비교되며, 해당 구간에는 lifecycle이 공/선수 물리 및 AI를 실행하지 않고 경기 시계만 진행한다.
- 따라서 이 구간에서 physics elapsed를 증가시키더라도 선수/공 위치는 적분되지 않는다. 이는 '경기 진행 중 벽시계가 흐른 시간'과 '실제로 물리 적분한 시간'이 다른 경우다.
- 계측 필드는 최소한 `wall_simulation_elapsed_ms`(엔진 tick으로 대표되는 실제 경과), `physics_integrated_ms`(실제 물리 업데이트가 수행된 시간), `match_clock_ms`(압축된 표시 경기 시계)를 구분하는 편이 정확하다.
- 단순 `physics_elapsed_ms += 10`을 모든 loop iteration에 적용하면 데드타임도 물리 적분된 것처럼 오해할 수 있다. 반대로 dead-time loop에서 clock을 멈추면 컷신/재개 시간이 경기 시계에 반영되지 않는다.
- 구현 시 dead-time tick은 `wall_simulation_elapsed_ms`와 `match_clock_ms`만 증가시키고, `physics_integrated_ms`는 실제 Light/Full physics update가 실행된 경우에만 증가시키는 방식으로 정의한다. physics tick timestamp를 실제 동작 타이머에 사용할 때 dead-time 동안의 대기시간을 포함해야 하는 이벤트는 별도 elapsed timer로 처리해야 한다.

### 15.3 Ball의 시간축 소비처 구분 보완
- Ball `begin_tick()`은 `context.current_tick()`을 `current_tick_cached`에 저장한다. `claim_cooldown`은 각 Ball update에서 1씩 감소하므로 실제 update 횟수 기준이다.
- Ball은 minute-based census도 `current_tick_cached`에서 분을 계산하는 경로를 가진다. 이 소비처는 물리 tick이 아니라 match clock 기반 tick을 읽어야 한다.
- 따라서 Ball timestamp를 일괄적으로 physics tick으로 전환하는 설계는 충분하지 않다. 최소한 `current_tick_cached`(물리), `current_match_tick_cached`(경기 시계)를 별도 유지하고, minute-based census 및 경기 분 집계는 후자를 사용해야 한다.
- Ball update가 실행되지 않는 dead-time 동안 cooldown이 감소하지 않는 기존 동작도 보존해야 한다. 즉, cooldown은 단순 wall elapsed가 아니라 Ball update 횟수에 종속된 카운터다.

### 15.4 현재 구현 게이트
- 18:1 표시 경기 시계 압축과 10ms 물리 적분은 서로 다른 값으로 구현해야 한다.
- 데드타임, Ball update cadence, Full/Light cadence, condition processing cadence를 서로 혼동하지 않도록 계측 항목을 분리한다.
- 아직 Open Football 코드, Native ABI, Godot 스크립트, DLL은 수정하지 않았다. 다음 코딩 단계에서는 먼저 테스트 가능한 clock primitive와 회귀 테스트를 추가하고, 기존 소비처를 시간축별로 단계적으로 이관한다.

## 16. 부상 치료·의료 교체·심리 타임스탬프 분류

추가 확인 파일:
- `player/injury.rs`
- `player/strategies/shared/states/injured/mod.rs`
- `officiating/injury_stoppage.rs`
- `psychology/lapse.rs`
- `flow/context/match_context.rs`
- `engine/run/lifecycle.rs`

### 16.1 부상 치료에 현재 혼합된 시간축이 존재
- `InjuryRisk::KNOCK_MS/HURT_MS/SERIOUS_MS`는 15초/60초/120초의 'match milliseconds'로 정의돼 있다.
- 부상 발생 시각은 `player.on_injury(severity, context.total_match_time)`로 저장된다.
- `CommonInjuredState::process()`는 `player.is_treated(context.total_match_time)`로 치료 완료를 판정한다.
- 반면 심각 부상에 따른 경기 재개 대기는 `InjuryStoppage::call()`에서 `context.current_tick() + treatment_ms / MATCH_TIME_INCREMENT_MS`로 계산되고, Ball restart hold tick에 저장된다.
- 따라서 `current_tick()`을 물리 tick으로 바꾸고 `total_match_time`을 18배 경기 시계로 유지하면, 재개 대기는 실제 60/120초를 유지하지만 선수의 치료 완료 판정은 18배 빨라진다. 예를 들어 60초 치료는 표시 경기 시계 60초가 3.33초 만에 지나므로 실제 약 3.33초에 끝나게 된다.
- 이 둘은 현재 같은 치료 지속시간을 서로 다른 시계로 측정하는 불일치다. 부상 치료는 실제 치료 대기시간이 필요한지, 축구 경기 시간으로 압축할지 정책을 명시해야 한다. 사용자 요구는 실제 선수·공 이동의 물리 속도에 관한 것이며 치료 시간 정책은 별도 확정이 없으므로 임의 선택하지 않는다.
- 안전한 구현은 `injury_started_match_ms`와 별도로 치료용 `injury_started_physics_ms` 또는 치료 deadline을 명시하고, InjuryStoppage hold와 CommonInjuredState가 동일한 정책/시간축을 사용하도록 하는 것이다. 단, goal celebration/dead-ball에서 실제 physics integration이 정지하는 동안 치료 대기시간을 흐르게 할지까지 테스트해야 한다.

### 16.2 의료 검사·교체 타이머는 경기 시계
- `run_medical_pass()`의 첫 의료 검사는 period clock 기준 3~8분 후, 후속 검사는 6~14분 후 실행된다.
- 부상 위험 계산의 `match_minute`도 `total_match_time / 60_000`을 사용한다.
- 의료 교체 검사는 매 경기 시계 1초 cadence로 제한된다.
- 이는 실제 치료가 완료되는 대기시간과 달리 '경기 몇 분에 의료 검사/교체 판단을 할지'를 정하는 타이머이므로 표시 경기 시계에 남겨야 한다.

### 16.3 심리·전술·플랜 기록
- `psychology/lapse.rs`에는 경기 tick timestamp 또는 duration expiry가 없고, 오류 통계의 15분 phase bucket은 경기 minute를 사용한다. 해당 통계는 표시 경기 시계에 연결한다.
- `MatchContext::record_plans()`와 `plans_as_read()`는 `current_tick()`으로 전술 플랜 이력을 저장하고 지연을 조회한다. 주석과 용도상 이는 선수에게 전술 변경이 전달되는 반응 latency이므로 physics/AI cadence tick으로 유지한다.
- `last_goal_tick` 및 `last_conceded_tick`은 약 1분 경기 시간 창으로 설명돼 있다. 이 값은 match tick으로 이관해야 한다.
- `PendingAdvantage.start_tick/expire_tick`은 경기 중 심판의 advantage window다. 실제 반응시간 기반인지 경기 시계 기반인지 해당 상수·생성부와 함께 추가 확인 후 분류해야 하며, 일괄 치환하지 않는다.

### 16.4 구현 전 필수 결정 및 테스트
1. 부상 치료 기간을 실제 경과시간으로 유지할지, 경기 시계로 압축할지 정책을 먼저 확정한다. 정책 확정 전 치료 deadline 관련 코드는 수정하지 않는다.
2. 치료 대기 중 dead-ball / goal celebration이 진행될 때 치료 deadline과 경기 재개 hold가 서로 어긋나지 않는지 테스트한다.
3. 의료 검사 cadence는 경기 시계, 치료 완료는 명시적으로 선택된 치료 시간축, 의료 교체는 기존 경기 시계 정책으로 분리한다.
4. 전술 plan history는 AI/physics tick, goal/concede recentness는 match tick으로 각각 이관한다.
5. 심판 advantage window는 생성부·만료부 전체를 확인한 뒤 시간축을 결정한다.

현재까지 확인한 내용은 정적 소스 조사다. Rust 소스, Native ABI, Godot 스크립트, DLL은 아직 수정하지 않았으며, 빌드나 경기 실행 검증도 수행하지 않았다.

## 17. 경기 시계 increment, stoppage ledger, 심판 advantage 최종 시간축 조사

### 17.1 핵심 발견: 단일 increment 상수는 물리·경기 시간에 동시에 사용됨
현재 `MATCH_TIME_INCREMENT_MS = 10`은 단순 물리 step 상수가 아니다.
- `MatchContext::increment_time()`: `MatchTime`과 `total_match_time`을 같은 10ms로 증가시킨다.
- `MatchContext::note_tick()`: MatchTally와 referee add-back/stoppage ledger에 동일한 10ms를 적립한다.
- `note_restart_wait()`: restart wait 통계에도 10ms를 적립한다.
- `current_tick()`: `total_match_time / 10`으로 계산한다.
- `InjuryStoppage`: treatment milliseconds를 이 상수로 나눠 restart hold tick을 만든다.

따라서 시간 분리는 `MATCH_TIME_INCREMENT_MS`를 단순히 180으로 바꾸는 작업이 아니다. 그러면 공의 물리 timestep, physics cooldown 및 모든 tick-based 타이머가 18배 커진다. 반대로 10을 유지한 채 total_match_time만 180씩 증가시키면 `current_tick()`이 경기 tick이 되어 physics timestamp가 18배 빨라진다.

필수 분리는 최소 다음 세 단위다.
- `PHYSICS_STEP_MS = 10`: 엔진 물리/AI iteration의 기본 step.
- `MATCH_CLOCK_STEP_MS = 180`: 표시 경기 시계의 한 iteration 증가량(18:1).
- `physics_tick`과 `match_tick`: 서로 다른 시간축의 인덱스.

### 17.2 Stoppage ledger는 경기 시계 increment를 사용해야 함
- `note_tick()`은 각 iteration의 PlayingTime을 분류하고, referee의 add-back 비율을 곱해 period stoppage time을 적립한다.
- 시간 압축 후에도 전·후반의 표시 경기 시계는 45분까지 진행되어야 하므로, 이 ledger 및 `MatchTally::note_tick`의 duration 인자는 10ms가 아니라 180ms여야 한다.
- Dead-ball iteration에서도 물리 업데이트는 없지만 경기 시계 및 referee ledger는 진행한다. 이 때 180ms가 적립되어야 기존 '경기 중 dead time' 의미를 보존한다.
- restart wait 통계도 경기 경과를 표현한다면 180ms 기준으로 바꿔야 한다. 반면 실제 restart hold countdown/cooldown은 Ball update 횟수 또는 별도 명시적 elapsed 기준으로 분리해야 한다.
- 추가시간은 매 tick 180ms를 무조건 추가하는 방식이 아니라 기존 referee add-back 계수에 180ms를 곱해 계산한다. period end 판정은 period clock과 added time의 경기 시계 기준으로 유지한다.

### 17.3 심판 advantage는 짧은 실제 반응시간 타이머
- `Referee::advantage_window_ticks()`는 80~180 engine ticks를 반환한다.
- 물리 step이 10ms이므로 이 창은 실제 0.8~1.8초다. 이는 심판이 공격 기회를 지켜보는 짧은 반응 창으로 해석하는 것이 타당하다.
- `PendingAdvantage.start_tick/expire_tick`은 경기 분이 아니라 실제 플레이 중 경과한 짧은 window이므로 physics/engine tick에 남긴다.
- 단, 정확한 생성/만료 caller는 저장소 코드 전체에서 추가 참조 검색이 필요하다. 이번 정적 확인만으로 해당 필드의 모든 사용처가 검증됐다고 주장하지 않는다.

### 17.4 골 직후 심리 창과 전술 전달 지연은 다른 시간축
- `last_goal_tick` 및 `last_conceded_tick`은 문서상 약 1분 경기 시간의 최근성 판정이다. match tick으로 이관한다.
- `record_plans()` / `plans_as_read()`는 팀 플랜 history와 선수/전술 반응 latency를 조회한다. 현재 tick cadence의 단위로 유지하되 이름을 `physics_tick` 또는 `decision_tick`으로 명확히 한다.
- `ActionLapse::errors_by_phase`의 15분 구간은 lapse 발생 시 전달되는 경기 minute를 사용하므로 match clock에 연결한다.

### 17.5 구현 순서 및 회귀 게이트 갱신
1. 먼저 `PHYSICS_STEP_MS`와 `MATCH_CLOCK_STEP_MS`를 분리한 Clock primitive 및 단위 테스트를 만든다. `current_tick()`의 기존 의미를 일괄 변경하지 않는다.
2. `MatchTime`, period 종료, `total_match_time`, referee stoppage ledger, match tally는 match clock으로 이관한다.
3. Ball physics, claim/restart cooldown, player state cadence, advantage window, tactical plan latency는 physics/decision tick으로 유지한다.
4. injury treatment duration은 사용자 정책 미확정이므로 이 단계에서도 변경하지 않는다. 다만 restart hold와 treatment completion이 동일한 정책 시간을 읽도록 후속 수정 대상에 표시한다.
5. 테스트는 최소한 10 physics steps → 100ms physics elapsed 및 1800ms match clock, 1500 physics steps → 15000ms real elapsed 및 270000ms match clock(45 match minutes), stoppage credit, dead-ball clock, extra-time boundary를 검증한다.
6. Godot live adapter의 tick budget은 별도로 조정한다. Rust clock 변경만으로 wall-clock 150초가 보장되는 것은 아니며, 100ms당 10 physics ticks의 안정적인 소비를 live adapter가 제공해야 한다.

이번 단계는 소스 정적 조사 및 설계 문서화다. Rust, Native ABI, Godot, DLL은 아직 수정하지 않았고 빌드/경기 실행도 하지 않았다.

## 18. 1단계 Clock 분리 기반 코드 반영 (2026-12-22)

### 반영 내용
- `PHYSICS_STEP_MS = 10`을 별도 상수로 추가.
- `MATCH_CLOCK_STEP_MS`를 분리하고, 기존 `MATCH_TIME_INCREMENT_MS`는 호환 alias로 유지.
- `MatchContext.simulation_elapsed_ms`: period iteration마다 증가하며 dead-time도 포함.
- `MatchContext.physics_elapsed_ms`: 실제 live ball/player tick이 실행될 때만 증가.
- `simulation_tick()`, `physics_tick()`, `note_physics_step()` API 추가.
- `run_live_tick()` 시작에서 실제 physics step을 기록.
- 기존 `current_tick()`, MatchTime, 경기 시계 증가량, stoppage ledger는 아직 기존 10ms 동작을 유지한다. 따라서 이번 반영만으로 18:1 시간 압축이나 선수 이동 속도 변화가 적용된 것은 아니다.
- `match_clock_tests.rs`에 simulation elapsed와 integrated physics elapsed가 독립적으로 누적되는 단위 테스트를 추가.

### 변경 파일
- `flow/context/match_context.rs`
- `flow/context/clock.rs`
- `flow/context/mod.rs`
- `engine/run/lifecycle.rs`
- `engine/tests/match_clock_tests.rs`

### 검증 상태
- GitHub 브랜치에서 5개 파일 변경 내용을 다시 fetch하여 반영 여부 확인.
- 컴파일 및 Rust 단위 테스트는 아직 실행하지 않음. GitHub Actions도 실행하지 않음.
- 다음 단계에서 반드시 `current_tick()` 소비처를 physics/AI tick과 match-clock tick으로 구분하고, 기존 Ball timestamp/cooldown 및 injury/restart timers의 시간축을 이관한 뒤에야 `MATCH_CLOCK_STEP_MS`를 180ms로 변경한다.

## 19. 18:1 경기 시계 적용 및 실시간 물리 cadence 반영 (2026-12-22)

### 코드 반영
- `PHYSICS_STEP_MS = 10` 유지.
- `MATCH_CLOCK_STEP_MS = 180` 적용. 경기 시계와 전·후반 경계는 엔진 iteration당 180ms 진행.
- `MatchContext.current_tick()`은 이제 `simulation_tick()`을 반환한다. 기존 공/선수 물리 timestamp, AI cadence, 짧은 반응 window는 10ms simulation tick을 유지한다.
- `MatchContext.match_tick()`을 별도 추가했다. 골/실점 최근성 기록은 match tick을 사용한다.
- 실점 직후 슈팅 억제 창을 기존 60초/45초에 해당하도록 333/250 match ticks로 환산했다.
- Ball은 simulation tick과 별도로 `current_match_time_ms_cached`를 보유하며, 분 단위 chase 진단은 match clock milliseconds를 사용한다.
- 부상 치료 restart hold는 180ms match tick이 아니라 10ms physics/simulation tick으로 환산하도록 수정했다.
- stoppage/tally/restart-wait 누적은 `MATCH_TIME_INCREMENT_MS` alias를 통해 180ms match-clock duration으로 집계된다.
- `match_start.gd`는 100ms 벽시계 간격마다 10 engine ticks를 실행하고, 프레임 지연 시 accumulator를 보존해 누락된 구간을 따라잡는다. 따라서 물리 simulation은 1:1 실제 시간, 경기 시계는 18:1 압축이 목표다.

### 수치 검증 기준 추가
- 새 단위 테스트: 15,000 iteration에서 match clock 2,700,000ms(45분), simulation elapsed 150,000ms(150초).
- 새 단위 테스트: simulation tick과 match tick을 분리하고, 실점 후 억제 window가 match clock duration으로 계산되는지 확인.
- 기존 stoppage/tally 테스트의 tick 수와 누적 ms 기대값을 180ms match tick에 맞게 조정.

### 미실행 / 남은 검증
- Rust 컴파일과 단위 테스트는 아직 실행하지 않음. GitHub Actions도 실행하지 않음.
- Godot 실시간 경기는 실행하지 않음. 실제 선수 이동거리/속도와 150초 하프 길이는 런타임 로그로 아직 확인되지 않았다.
- 다음 검증은 Rust 최소 테스트 및 native DLL 빌드 후, 사용자 승인하에 짧은 실시간 fixture를 실행하여 wall elapsed, simulation elapsed, match clock, player displacement를 함께 기록하는 방식으로 진행한다.

### 경계 tick 보정
- `increment_time()`은 현재 period clock이 종료 시각에 도달했는지 먼저 확인한다.
- 마지막 180ms clock step은 period 종료 시각에 맞춰 clamp하고 해당 iteration의 물리 처리를 실행한다.
- 다음 iteration에서 period 종료를 반환하므로 종료 시각 이후의 phantom clock tick을 만들지 않는다.
- 시뮬레이션 elapsed 카운터는 실제 period iteration body에 진입했을 때만 증가한다. 마지막 period 경계 확인용 호출은 simulation/physics elapsed에 포함되지 않는다.

## 20. 검증 실행 배치 및 부상 재개 타이머 정합성 (2026-12-22)

- 부상 치료 후 재개 대기 tick 변환을 `MATCH_CLOCK_STEP_MS` 기준으로 정정했다. 치료 지속시간과 경기 시계가 같은 시간축을 사용하도록 맞춘 것이며, 실제 물리 tick 기준으로 치료 시간을 늘리거나 줄이지 않는다.
- 새 실행 스크립트 `tools/verify_match_clock_and_build_release.bat` 추가.
  1. 10ms physics / 180ms match clock 소스 설정 확인
  2. Open Football의 `match_clock_tests` 집중 단위 테스트 실행
  3. `native/Cargo.toml` 기준 Release DLL 빌드
  4. `dll/fc_sim_native.dll` 교체 및 GDExtension 설정 생성
  5. 빌드 산출물과 설치 DLL의 SHA256 일치 확인
- 기존 Cargo 산출물을 지우는 `cargo clean`은 실행하지 않는다.
- 배치 파일은 실패 시 STAGE, EXIT_CODE, CAUSE, 로그 마지막 60줄을 CMD에 표시한다.
- 이 스크립트는 아직 사용자 PC에서 실행되지 않았다. Rust 테스트 통과, DLL 빌드 및 Godot 로드 성공으로 보고하지 않는다.
