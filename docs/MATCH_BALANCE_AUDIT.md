# FC_Sim 경기 밸런스 소스 감사

대상 브랜치: `upgrade/open-football-2.0.0`

## EPL 2025-26 수치 기준

- 경기당 슈팅: 양 팀 합계 **25.01회** (팀당 **12.505회**)
- 경기당 득점: 양 팀 합계 **2.75골** (팀당 **1.375골**)
- 득점/슈팅 비율: **10.9956%**
- 적용된 슈팅 기준값: **0.855**. 과거 엔진 측정점 0.840=13.2회/팀, 0.880=11.5회/팀 사이에서 보간한 값이다.
- 슈팅 품질 배율 **1.10x**, 유효 슈팅 배율 **33.0/30.7x**를 적용했다. 실제 경기 평균 달성 여부는 경기 시뮬레이션 없이 확정하지 않는다.

세부 산식과 검증 범위는 `docs/PREMIER_LEAGUE_2025_26_NUMERIC_CALIBRATION.md` 참조.

## 분류 원칙

- **게임 설정 조절값**: 경기 판정식에 직접 연결되고, 한 값의 의미와 영향 방향을 설명할 수 있으며, 유효 범위를 검증할 수 있는 값.
- **엔진 내부 보정값**: 판정식에 실제 사용되지만 다른 상수·선수 능력치·상황값과 결합되어 있어 독립 조절 시 결과를 재보정해야 하는 값.
- **전술/선수 데이터**: 경기 중 판단 입력으로 사용되지만 전술 화면이나 선수 데이터에서 관리해야 하는 값.
- **규격/진단값**: 경기장·시간·물리 규격 또는 진단용 임계값으로, 일반 밸런스 설정에 노출하지 않는 값.

## 실제 게임 설정에 연결한 값

| 키 | 기본값 | 허용 범위 | 판정식에서의 역할 | 상태 |
|---|---:|---:|---|---|
| `shot_bar_base` | 0.855 | 0.500–1.200 | 슈팅 의향(Appetite)과 비교하는 기준선. 낮추면 슈팅 선택이 쉬워짐 | 라이브 경기 엔진 연결 |
| `shot_settle_ms` | 900,000 ms | 0–1,800,000 ms | 경기 초반 슈팅 의향 보정이 0.55에서 1.00으로 선형 회복하는 시간. 0이면 비활성화 | 라이브 경기 엔진 연결 |
| `box_approach` | 0.480 | 0.400–0.480 | 공격 전개가 이 지점에 도달하면 박스 점유 선수가 자기 구역으로 접근 시작 | 라이브 경기 엔진 연결 |
| `box_strike` | 0.650 | 0.650–0.850 | 박스 점유 선수가 마무리 위치에 도달하는 공격 전개 기준 | 라이브 경기 엔진 연결 |
| `evasion_offset` | 64.0 u | 28–64 u | 마커 회피 시 기존 이동 목표에 더하는 최대 오프셋 | 라이브 경기 엔진 연결 |
| `evasion_edge` | 0.850 | 0.500–0.850 | 공격수와 마커의 능력 차이가 오프더볼 경합에 반영되는 강도 | 라이브 경기 엔진 연결 |
| `marking_read_span` | 24.0 ticks | 14–24 ticks | 수비수의 마킹 예측 오차가 능력치 차이에 따라 벌어지는 범위 | 라이브 경기 엔진 연결 |

슈팅 기준값 기본값 0.855는 EPL 2025-26 슈팅 수치에 맞춘 FC_Sim 캘리브레이션 값이다. 나머지 기본값과 조절 범위는 엔진 소스 및 기존 A/B·캘리브레이션 근거를 따른다. 초반 안정화 시간은 경기 시작 직후 슈팅 의향에 곱해지는 보정의 지속 시간을 정한다. 박스 진입 지점은 슈팅 거리 분포에, 마커 회피와 읽기 범위는 오프더볼 리셉션·공간 창출에 영향을 줄 수 있다.

슈팅 기준값 0.855는 최종 슈팅 임계값 그 자체가 아니다. 실제 판정에서는 거리 완화, 분산, 선수단 보정 및 하한이 함께 반영된다.

설정은 `user://match_balance.cfg`에 저장된다. 라이브 경기 시작 시 설정값을 네이티브 payload에 전달하고, 경기 화면의 설정 창에서 값을 변경하면 `update_live_fixture_balance`가 해당 `LiveMatchEntry`의 밸런스 스냅샷을 교체하고 다음 advance에서 확인할 pending 플래그를 설정한다. 다음 `advance_live_fixture` 호출에서 엔진 override를 활성화한 직후 getter 7개를 읽어 `[FC_Sim][MatchBalanceTickApplied]`로 기록한 다음 엔진 틱을 진행한다. 따라서 로그는 다음 틱 직전 실제 엔진 getter readback을 증명하며, 이미 처리된 판정에는 소급 적용하지 않는다. 시즌 전체 자동 시뮬레이션 API에는 이 설정을 전달하지 않는다.

## 슈팅 판정식 내부 보정값

확인 위치: `vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/attacking/forward_shot_decision.rs`

| 상수/입력 | 기본값 | 실제 역할 | 일반 설정에서 제외한 이유 |
|---|---:|---|---|
| `LONG_RANGE_RELIEF` | 0.140 | 장거리 구간의 슈팅 기준선 완화량 | 거리별 슈팅 비율을 직접 재형성 |
| `LONG_RANGE_FLOOR` | 0.200 | 거리 완화 후 기준선 하한 | 장거리뿐 아니라 근거리 완화에도 연결 |
| `RELIEF_REFERENCE_BASE` | 0.520 | 거리 완화·분산·하한 보정이 맞춰진 기준점 | 기준값 변경 시 거리 곡선 전체의 모양이 달라질 수 있음 |
| `STRETCH_COST` | 0.450 | 뻗는 동작/불안정한 균형에서 의향 감소 | 신체 상태·볼 컨트롤 판정과 결합 |
| `FIRST_TIME_COST` | 0.800 | 공을 받은 직후 첫 터치 상황의 의향 감소 | 수신·터치 모델과 함께 보정해야 함 |
| `ShotBarPopulation::REFERENCE` | 0.638 | 양 팀 공격 수준 보정의 기준점 | 엔진 모집단 보정용 기준 |
| `ShotBarPopulation::SLOPE` | 0.000 | 팀 수준에 따른 기준선 기울기 | 현재 0으로 비활성화. 0이 아닌 값은 재보정 근거 없이 켜지 않음 |
| `MIN_SCALE` / `MAX_SCALE` | 1.000 / 1.350 | 모집단 보정 배율 제한 | 상위 보정의 안전 레일 |

기존 환경변수 `FC_SIM_SHOT_BAR` 및 `OF_SHOT_BAR`는 프로세스 시작 후 한 번 읽는 기본값 경로다. `OF_SHOT_SETTLE_MS`는 슈팅 의향의 초반 안정화 시간이며 기본값은 900,000ms다. 세 값은 현재 라이브 설정으로 명시적으로 덮어쓸 수 있다. `OF_BAR_POPQ`도 한 번 읽는 보정용 환경변수지만 현재 기본 기울기 0.0이므로 게임 설정에 넣지 않았다.

라이브 설정은 전역 프로세스 값으로 경기 전체에 남겨두지 않는다. 네이티브는 각 `LiveMatchEntry`에 설정 스냅샷을 보관하고, 해당 라이브 세션의 `advance` 호출 동안에만 Rust thread-local override를 RAII guard로 활성화한다. 호출이 끝나면 자동 해제되므로 같은 프로세스의 일정 일괄 시뮬레이션이나 다른 스레드에 설정이 새지 않는다.

## 다른 경기 영역에서 확인한 내부 상수

아래 값들은 소스에 존재하며 실제 판단·위치 계산에 사용되는 값이다. 이들을 단순히 슬라이더로 공개하면 각 모델의 기준점이 달라져 재검증 없이 경기 결과가 크게 변할 수 있으므로 현재는 읽기 전용 감사 정보로 분류했다.

### 공격 움직임 / 지원 위치

소스: `.../attacking/box_movement.rs`, `.../attacking/movement.rs`, `.../attacking/support.rs`

- 박스 접근/타격 단계: `APPROACH=0.48`, `STRIKE=0.65` — 현재 게임 설정의 `box_approach` / `box_strike`로 라이브 경기에서 조절 가능
- 박스 움직임 cadence: `WORK_PERIOD_MS=4000`, `WORK_BASE=5.0`, `WORK_SKILL=9.0`
- 정착/공격 상태 가중치: `SETTLE_HOLD=26.0`, `SETTLE_ATTACK=8.0`
- 지원 위치: `NEAR=76.0`, `FAR=160.0`, `CONTEST=44.0`
- 지원 위치 가중치: `W_OWN=0.62`, `W_SHADOW=0.26`, `W_FORWARD=0.12`
- 혼잡 판정: `CONGESTION_RADIUS=15.0`, `CONGESTION_THRESHOLD=6`

### 패스 / 드리블

- 마커 회피 조절값: `evasion_offset`(28–64), `evasion_edge`(0.50–0.85), `marking_read_span`(14–24). 이 값들은 각각 이동 오프셋, 공격수-마커 능력차 반영 강도, 수비수의 읽기 범위에 영향을 준다. 기본값은 소스 캘리브레이션 값인 64 / 0.85 / 24다.

- 패스는 `attacking/passing.rs`의 공간·안전 점수 조합으로 판단되며, 해당 파일에서 별도의 단일 패스 성공률 슬라이더는 확인되지 않았다.
- 드리블은 `duels/dribble_duel.rs`의 공격자/수비자 기술 대결과 능력치 기반 결과로 처리된다. 단일 성공률 상수 하나로 설명할 수 있는 구조가 아니다.
- 마커 회피(`duels/marker_evasion.rs`)는 `MARK_RADIUS=60.0`, `MAX_OFFSET=64.0`, `EDGE_SPREAD=0.85`, `DOUBLE_MOVE_PERIOD_MS=2200`, `CHECK_FRACTION=0.35` 등을 사용한다. `MAX_OFFSET`, `EDGE_SPREAD`, `READ_SPAN=24.0`은 기존 A/B 범위를 제한해 라이브 설정에 연결했다. 반경·주기·체크 비율은 읽기 전용이다.

### 수비 / 압박 / 클리어링

소스: `defending/pressure.rs`, `defending/defensive.rs`, `defending/clearance.rs`

- 압박 모델에는 `BAND=0.40` 등의 내부 구분값이 있다.
- 수비 위치/커버에는 `THREAT_SCAN_DISTANCE=100.0`, `DANGEROUS_RUN_SPEED=0.40`, `DANGEROUS_RUN_ANGLE=0.5`, `ENGAGEMENT_DISTANCE=60.0`, `COVER_MAX_DISTANCE=140.0`, `HELP_SCAN_RADIUS=120.0`, `OFFSIDE_MARGIN=8.0` 등이 사용된다.
- 클리어링 판단에는 위험 깊이, 아웃렛 거리, 압박 허용치 등 여러 값이 함께 사용된다. 예: `DANGER_DEPTH=132.0`, `OUTLET_RANGE=220.0`, `TOLERANCE_BASE=0.40`, `TOLERANCE_SKILL=0.42`.
- 이 값들은 압박 강도나 태클 성공률 하나를 직접 뜻하지 않는다. 경기 전술(압박/수비 라인)과 선수 능력치가 이미 입력으로 작동한다.

### 세트피스

소스: `attacking/dead_ball_strike.rs`

- 프리킥/페널티의 빗나감, 벽 높이·간격, 킥 속도·낙하 등을 구성하는 상수가 다수 존재한다.
- 예: `CENTRAL=0.17`, `MISS_FLOOR=0.03`, `MISS_SPREAD=0.12`, `WALL_CLEARANCE=2.4`, `PACE_FLOOR=1.7`, `PACE_SPREAD=0.4`.
- 세트피스 전용 모델이므로 일반 슈팅 선택 기준과 분리해야 한다.

### 패스 선택 / 스루패스

소스: `strategies/shared/passing/evaluator.rs`, `strategies/shared/passing/through_ball.rs`

- 패스 평가기에는 `LONG_PASS_DISTANCE=240.0`, 공간 반경 `8.0/18.0/30.0`, 페널티 박스 `132.0 × 72.0`, `MIN_PASS_SCORE=0.15` 등이 있다.
- 스루패스 모델은 `BAR_BASE=0.60`, `BAR_SPREAD=0.30`, 거리 `9–45m`, 리드 거리 `5–22m`, 통로 폭 `2.6m`, 골키퍼 keepout `9m` 등을 사용한다.
- 이 값들은 패스 후보 평가와 통로·수비 경합을 함께 구성한다. 단일 패스 성공률이 아니므로 현재는 읽기 전용이다.

### 골키퍼 선방 / 처리

소스: `ball/ball/contest/save.rs`, `strategies/shared/players/ops/skill/goalkeeper_skill.rs`

| 상수 | 기본값 | 역할 |
|---|---:|---|
| `SKILL_FLOOR` / `SKILL_SLOPE` | 0.510 / 0.265 | 골키퍼 능력치가 선방 모델에 반영되는 중심 수준과 능력 차이 폭 |
| `MIN_SAVE` / `MAX_SAVE` | 0.080 / 0.920 | 선방 확률 안전 범위 |
| `CENTRED_BASE` / `STRETCH_PENALTY` | 1.120 / 0.420 | 슈팅이 골키퍼 정면에서 얼마나 벗어났는지에 따른 기하 난도 |
| `HOLD_BASE` / `HOLD_DIFFICULTY` | 0.710 / 1.300 | 선방 후 공을 잡아내는 비율과 슈팅 난도 보정 |
| `POPULATION_HANDLING` / `HANDS_SPREAD` | 0.530 / 1.100 | 핸들링 능력 차이의 중심값과 영향 폭 |
| `SAFE_SHARE` | 0.680 | 잡지 못한 선방 중 안전한 방향으로 쳐내는 비율 |
| `FULL_STRETCH_TICKS` | `45 × SHOT_TEMPO` | 최대 다이빙 범위에 도달하는 시간 |

이 계수들은 선방률·캐치율·리바운드 위험이 서로 연결되어 있다. 개별 조절은 선방률만 바꾸지 않고 골·세컨드볼·코너 공급까지 바꾸므로 캘리브레이션 재검증 전에는 노출하지 않는다.

### 선수 능력치 / 체력

- `skill/effective_skill.rs`는 피로, 경기 후반 정신적 저하, 교체 선수의 경기 템포 적응 등을 기술 능력에 반영한다. 피로 상한은 기술 0.22, 정신 0.18, 폭발력 0.32이며 정상 컨디션 기준은 0.80이다.
- `skill/goalkeeper_skill.rs`는 골키퍼 전용 능력 조합을 제공한다. 모집단 읽기 기준은 0.479다.
- 슈팅 기준 슬라이더는 슈팅 선택 확률에 관여하며, 슈팅 정확도/xG/골키퍼 선방률을 직접 조정하지 않는다.

### 공 궤적 / 물리 규격

소스: `ball/ball/flight/ballistics.rs`, `flight/motion.rs`, `flight/roll.rs`

- 지면 마찰 `GROUND_FRICTION=0.0016`, 중력 `GRAVITY_PER_TICK=9.81 × 0.01 × 0.01`, 공기 저항 `AIR_DRAG_PER_TICK=0.04 × 0.016 / 0.43`, 바운스 계수 `0.30` 등이 사용된다.
- 회전·마그누스 계수, 최대 스핀, 속도 상한, 정지 임계값도 공의 실제 이동 궤적을 결정한다.
- 이 값들은 경기 밸런스보다는 공의 물리 규격·단위 체계에 해당하므로 설정 탭에서 조절하지 않는다.

### 기존 개발용 A/B 스위치

다음 환경변수는 경기 결과에 영향을 줄 수 있지만, 숫자형 밸런스 계수가 아니라 모델을 켜고 끄거나 과거 판정 경로를 복원하는 개발·회귀검증 스위치다. 일반 게임 설정에는 노출하지 않는다.

- 공격/공간: `OF_BOX_STAGE_OFF`, `OF_EVASION_LEGACY`
- 압박/선수 능력: `OF_TEAMWORK_PRESS_OFF`, `OF_LATE_ATTENTION_OFF`
- 골키퍼/선방 경로: `OF_KEEPER_TIP`, `OF_SAVE_SETTLE`, `OF_SAVE_AT_LINE`, `OF_SAVE_BEATEN`

이 스위치들은 전체 판정 경로를 바꾸므로 일반 사용자가 조절하는 밸런스 슬라이더와 분리한다.

## FC_Sim 쪽 기존 입력과 진단

- 경기 전술 입력은 별도 저장값으로 전달된다: mentality, build_up, pressing, defensive_line, width, tempo. 이는 경기 밸런스 전역 계수가 아니라 사용자가 선택하는 전술 입력이다.
- 선수 능력치/컨디션/체력은 커리어 상태 payload를 통해 경기 엔진에 전달된다.
- 경기 정체 감지용 위치 epsilon 및 로그 주기는 진단값이며, 선수 이동 속도나 경기 판정을 직접 조절하는 밸런스값으로 취급하지 않는다.
- 경기장 좌표/크기, 시간 규칙, 선수 포지션 규격은 밸런스 슬라이더로 노출하지 않는다.

## 구현 및 검증 상태

- [x] 7개 조절값 저장: `user://match_balance.cfg`
- [x] 설정 화면에 `경기 밸런스` 탭 및 항목별 설명/기본값/범위 표시
- [x] 라이브 경기 시작 payload에 7개 값 포함
- [x] 네이티브 브리지에서 각 범위 검증 및 엔진 override 적용
- [x] 경기 시작 로그 `[FC_Sim][MatchBalanceApplied]`에 각 엔진 getter readback 출력
- [x] 경기 중 설정 창에서 7개 값을 변경하고 다음 엔진 틱부터 적용하는 네이티브 API 및 UI 연결
- [x] 경기 시작 실패·취소·종료 시 모든 live override 해제
- [x] 한 런타임 스레드에서 라이브 경기 중복 시작 차단
- [x] 사용자가 실행한 `tools/verify_match_balance_settings.bat`: Rust 집중 테스트, native check, Release DLL 빌드·설치·해시 검증, Godot 4.7.2 설정 화면 Smoke Test 통과
- [x] 검증 로그에서 `settings=7 sliders=7 tabs=2 native_extension=true` 확인. 실제 경기는 시작하지 않았고 경기 tick은 0
- [x] 네이티브 라이브 설정 guard의 7개 값 적용 및 종료 후 기준값 복원 회귀 테스트 추가. 다음 검증 실행에서 별도 테스트 stage로 실행하도록 BAT 연결
- [ ] 새 네이티브 guard 회귀 테스트의 로컬 실행 결과 확인
- [ ] 새 실시간 변경 API 포함 Release DLL 빌드 및 Godot 경기 화면 Smoke Test
- [x] 실시간 변경값을 다음 advance에서 getter 7개로 재확인하고 `[MatchBalanceTickApplied]` 로그를 남기는 readback 계측 추가
- [ ] 실제 경기 중 슬라이더 변경 후 `MatchBalanceUpdated` / `LIVE_BALANCE_UPDATE_CONFIRMED` / `MatchBalanceTickApplied` 로그와 다음 틱 적용 확인
- [ ] 패스·드리블·수비·골키퍼·세트피스·움직임 모델별 독립 조절값은 후속 계측/재보정 후 추가

이 감사는 실제 경기 전략/판정 경로에서 확인한 값과 그 역할을 분류한 것이다. 모든 내부 상수를 게임 설정에 노출하는 것은 목표가 아니다. 독립적인 의미와 검증 방법이 확인된 값만 조절 가능하게 유지한다.


## 사용자용 경기 밸런스 설정 설명 — 값을 올리거나 내리면?

이 절은 설정 화면의 7개 슬라이더를 사용자가 경기 장면과 연결해 이해할 수 있도록 정리한 설명이다. 기본값은 현재 설정 코드의 기본값이며, 증가/감소 효과는 각 설정의 소스 감사에서 확인한 판정 역할을 기준으로 설명한다.

### 1. 슈팅 기준값 — `shot_bar_base`

- 기본값: **0.855**
- **값을 높이면:** 슈팅 선택 기준이 높아져 슈팅을 선택하기 어려워진다. 슈팅 시도가 줄고, 패스 등 다른 공격 선택이 상대적으로 늘어날 수 있다.
- **값을 낮추면:** 슈팅 선택 기준이 낮아져 슈팅을 더 쉽게 선택한다. 슈팅 시도가 늘어날 수 있다.
- **너무 높으면:** 좋은 기회에서도 슈팅하지 않고 다른 선택을 할 수 있다.
- **너무 낮으면:** 불리한 위치나 상황에서도 슈팅을 시도할 수 있다.
- **주의:** 슈팅 정확도, xG 또는 골키퍼 선방률을 직접 조절하는 값은 아니다.

### 2. 슈팅 안정화 시간 — `shot_settle_ms`

- 기본값: **900,000ms (15분)**
- **값을 높이면:** 경기 시작 직후 낮게 적용되는 슈팅 의향 보정이 더 오래 지속된다. 초반 슈팅이 적은 상태가 길어진다.
- **값을 낮추면:** 슈팅 의향이 정상 수준으로 더 빨리 회복되어 초반부터 슈팅 선택이 활발해질 수 있다.
- **0으로 설정하면:** 초반 안정화 보정이 비활성화된다.
- **너무 높으면:** 경기 초반 공격이 지나치게 소극적으로 보일 수 있다.
- **주의:** 경기 전체의 슈팅 기준을 바꾸는 값이 아니라 경기 초반 슈팅 의향이 회복되는 시간에 영향을 준다.

### 3. 박스 접근 기준 — `box_approach`

- 기본값: **0.480**
- **값을 높이면:** 공격 전개가 더 진행된 뒤 박스 점유 선수들이 자기 구역으로 접근하기 시작한다. 박스 접근 움직임이 늦어질 수 있다.
- **값을 낮추면:** 더 이른 공격 전개 단계부터 박스 접근 움직임을 시작한다.
- **너무 높으면:** 공격수의 박스 침투가 늦어져 박스 안 공격 숫자가 부족할 수 있다.
- **너무 낮으면:** 공격수들이 너무 일찍 박스에 모여 공격 전개 공간이 좁아질 수 있다.

### 4. 박스 마무리 기준 — `box_strike`

- 기본값: **0.650**
- **값을 높이면:** 공격 전개가 더 진행된 뒤 마무리 위치에 도달하는 기준이 충족된다. 마무리 위치를 잡는 움직임이 늦어질 수 있다.
- **값을 낮추면:** 더 이른 공격 전개 단계부터 마무리 위치를 잡으려는 움직임이 시작된다.
- **너무 높으면:** 마무리 위치 선점이 늦어져 공격 기회를 놓칠 수 있다.
- **너무 낮으면:** 공격 전개가 충분히 진행되기 전에 마무리 위치로 움직일 수 있다.
- **주의:** 슈팅 버튼/선택 기준이나 슈팅 정확도를 직접 변경하는 값은 아니다. 박스 안 공격 움직임 단계의 기준이다.

### 5. 수비수 회피 거리 — `evasion_offset`

- 기본값: **64.0**
- **값을 높이면:** 마커를 피할 때 기존 이동 목표에서 더 큰 오프셋을 사용할 수 있어 수비수와 간격을 벌리는 움직임이 커질 수 있다.
- **값을 낮추면:** 회피 이동 오프셋이 작아져 기존 목표 주변에서 움직임을 유지한다.
- **너무 높으면:** 공격수가 불필요하게 크게 돌아가거나 움직임이 과해질 수 있다.
- **너무 낮으면:** 마커와의 간격을 만들기 어려워 수비수에게 쉽게 붙잡힐 수 있다.

### 6. 회피 능력 차이 반영 — `evasion_edge`

- 기본값: **0.850**
- **값을 높이면:** 공격수와 마커의 능력 차이가 오프더볼 경합에 더 강하게 반영된다. 능력이 좋은 공격수와 그렇지 않은 공격수의 회피 결과 차이가 커질 수 있다.
- **값을 낮추면:** 능력 차이가 경합 결과에 미치는 영향이 줄어들어 선수 간 회피 결과 차이가 완만해질 수 있다.
- **너무 높으면:** 능력치가 좋은 선수에게 회피 우위가 지나치게 집중될 수 있다.
- **너무 낮으면:** 선수 능력치 차이가 오프더볼 움직임에서 잘 드러나지 않을 수 있다.

### 7. 수비 마킹 예측 범위 — `marking_read_span`

- 기본값: **24.0 ticks**
- **값을 높이면:** 능력 차이에 따라 수비수의 마킹 예측 오차가 벌어지는 범위가 커진다. 공격수의 움직임을 놓치거나 위치를 잘못 예측하는 장면이 늘어날 수 있다.
- **값을 낮추면:** 예측 오차 범위가 줄어들어 수비수의 마킹 위치가 더 안정적으로 유지될 수 있다.
- **너무 높으면:** 수비수가 공격수의 움직임을 자주 놓칠 수 있다.
- **너무 낮으면:** 수비수가 공격수의 움직임을 지나치게 정확하게 따라가 공격수가 공간을 만들기 어려워질 수 있다.

### 한눈에 보는 증가/감소 효과

| 설정 | 값을 높이면 | 값을 낮추면 |
|---|---|---|
| 슈팅 기준값 | 슈팅 선택 감소 | 슈팅 선택 증가 |
| 슈팅 안정화 시간 | 초반 슈팅 억제 기간 증가 | 초반 정상 회복 빨라짐 |
| 박스 접근 기준 | 박스 접근 시작 늦어짐 | 박스 접근 시작 빨라짐 |
| 박스 마무리 기준 | 마무리 위치 진입 늦어짐 | 마무리 위치 진입 빨라짐 |
| 수비수 회피 거리 | 더 큰 회피 오프셋 | 더 작은 회피 오프셋 |
| 회피 능력 차이 반영 | 선수 능력 차이 영향 증가 | 선수 능력 차이 영향 감소 |
| 수비 마킹 예측 범위 | 마킹 예측 오차 범위 확대 | 마킹 예측 오차 범위 축소 |

### 해석 및 조정 시 주의사항

- 이 설정들은 공격 선택과 오프더볼 움직임에 관여한다. 패스 성공률, 드리블 성공률, 슈팅 정확도, 골키퍼 선방률을 직접 조절하는 슬라이더는 아니다.
- 각 값은 허용 범위 안에서만 조절한다. 현재 허용 범위는 `scripts/systems/match_balance_settings.gd`의 `LIMITS`가 기준이다.
- 값 변경은 설정 저장 후 다음 라이브 경기 엔진 진행에 적용된다. 이미 끝난 판정에는 소급 적용되지 않는다.
- 표의 증가/감소 방향은 소스에서 확인한 설정 역할에 대한 설명이다. 실제 경기에서 변화의 크기와 부작용은 경기 로그 및 대표 경기 비교로 검증해야 한다. 실측하지 않은 득점·슈팅 증가량을 보장하지 않는다.

## 2026-12-26 실경기 로그 기반 개선

대상 로그는 `Log/0000001.txt`이며, 해당 로그의 실제 fixture는 `2027:K1:R22:SUWON_FC:SUWON_BLUEWINGS`다. 이 로그에서 확인한 약 210초의 공 위치 정체 후보와 경기 중 밸런스 변경 전후 진단 혼합 문제를 대상으로 아래 계측/분류를 보완했다.

### 반영한 코드 변경

- `scripts/screens/match_start.gd`
  - 기존에는 `dead_time_reason` 문자열이 남아 있기만 해도 현재 `playing_phase=Live`를 정상 세트피스로 오분류할 수 있었다.
  - 이제 `playing_phase`가 `Dead*`일 때만 정지 상태를 `EXPECTED_STOPPAGE`로 분류한다. phase가 `unknown`일 때만 비어 있지 않은 dead-time reason을 보조 근거로 사용한다.
  - 공이 정지했지만 phase가 `Live`라면 `BALL_STATIONARY_DURING_LIVE_PLAY`로 별도 기록한다.
  - 네이티브 advance 한 번이 100ms 이상 걸리면 `[MatchAdvanceSlowCall]`에 호출 소요시간, tick budget, 프레임 delta, 누적기(accumulator), 경기 시계와 상태를 출력한다.

- `native/src/lib.rs`
  - 각 `advance_live_fixture` 호출에서 엔진 advance 실행시간을 측정한다. 100ms 이상 걸린 호출만 `[FC_Sim][LiveAdvancePerfDiag]`로 기록해 로그량을 제한한다.
  - 기록에는 tick budget과 advance 전후 경기 시계 차이를 포함한다. 이를 통해 느린 네이티브 엔진 호출과 Godot 메인 루프/프레임 공급 지연을 구분할 수 있다.
  - 라이브 밸런스 변경이 다음 advance에 적용되기 직전 `PRE_BALANCE_UPDATE` 슈팅 진단을 출력하고, 슈팅 helper 및 거리별 진단 카운터만 초기화한다. 경기 상태/선수/공/시계는 초기화하지 않는다.
  - 변경 적용 이후 최종 진단은 `FINAL_WHISTLE`로 기록되므로 이전 설정 구간과 새 설정 구간의 슈팅 선택 통계가 한 aggregate에 섞이지 않는다.

### 검증 상태 / 다음 확인

- 소스는 `balance/match-balance`에 반영했다. `main`에는 반영하지 않았다.
- 아직 로컬 Rust 빌드, Godot 스크립트 검사, 실제 경기 재생은 실행하지 않았다. GitHub Actions도 실행하지 않았다.
- 다음 로컬 검증에서 확인할 로그:
  - `[MatchBallStallCandidate]`: Live 공 정체가 `BALL_STATIONARY_DURING_LIVE_PLAY`로 분류되는지
  - `[MatchAdvanceSlowCall]` 및 `[FC_Sim][LiveAdvancePerfDiag]`: 100ms 이상 지연이 Godot 호출 구간과 네이티브 엔진 구간에서 함께 나타나는지
  - `[FC_Sim][MatchBalanceDiagnosticBoundary]`, `[FC_Sim][ForwardShotDecisionDiag]`, `[FC_Sim][ForwardShotOpportunityBand]`: 변경 전/후 슈팅 선택이 별도 구간으로 기록되는지
- 이 로그만으로 `shot_bar_base` 또는 다른 슈팅 임계값을 추가 하향하는 것은 보류했다. 155회 appetite roll 중 153회 Hold라는 결과는 심각한 억제 신호지만, 같은 경기 중 설정이 바뀌었고 전후 구간이 합산되어 있어 추가 하향 폭을 정할 근거가 충분하지 않다. 먼저 분리된 전후 통계를 확보한다.
### 2026-12-26 추가 개선 — 라이브 경기 프레임 정체 후 무제한 catch-up 방지

- `scripts/screens/match_start.gd`의 `_process()`가 프레임 누적 시간만큼 `while` 루프를 제한 없이 반복하던 구조를 수정했다.
- 창/OS 정지 후 큰 `delta`가 들어와도 한 프레임에서 수천 번의 네이티브 advance를 연속 호출하지 않도록 입력 delta를 최대 0.25초로 제한한다.
- 한 렌더 프레임에서 엔진 advance는 최대 3회로 제한한다.
- 초과된 프레임 시간은 경기 시뮬레이션 시간에 반영하지 않는다. 즉, 앱/창이 멈춘 시간을 경기 진행으로 한꺼번에 따라잡지 않고 경기 진행을 일시 정지한 것으로 처리한다.
- 진단 로그:
  - `[MatchFrameDeltaClamped]`: 큰 프레임 지연과 버린 wall-time 기록
  - `[MatchFrameAdvanceBacklog]`: 프레임당 advance 제한으로 남은 누적 시간 기록
  - 기존 `[MatchAdvanceSlowCall]` / `[FC_Sim][LiveAdvancePerfDiag]`: 각각 Godot 호출 전체와 Rust 엔진 내부 처리시간 비교
- 목적은 실제 210초 정체의 원인을 단정하는 것이 아니라, 장시간 프레임 지연이 무제한 catch-up으로 이어져 메인 스레드를 추가로 막는 2차 문제를 예방하는 것이다.

검증 상태:
- [x] GitHub 브랜치에 프레임 delta 제한 및 프레임당 advance 상한 반영
- [x] 수정된 `_process()` 구간 원격 파일 재조회 및 구조 확인
- [ ] 로컬 Godot 4.7.2 스크립트 파싱/프로젝트 빌드
- [ ] 로컬 Rust focused tests 및 Release DLL 빌드
- [ ] 실제 경기에서 프레임 지연 로그 확인 (사용자 시작 승인 필요)
### 2026-12-26 검증 스크립트 보강

- `tools/verify_match_balance_settings.bat`에 Godot 4.7.2의 `--check-only --script res://scripts/screens/match_start.gd` 검증 단계를 추가했다.
- Rust focused tests / native check / Release DLL 생성 및 해시 확인 후, 라이브 경기 화면 스크립트 자체의 파싱을 검사한다.
- 파싱 단계는 실제 게임 실행이나 경기 advance를 호출하지 않는다.
- 실패 시 `STAGE`, `EXIT_CODE`, `CAUSE`와 파싱 로그 경로를 CMD에 표시한다.
- 아직 사용자의 Windows 로컬 환경에서 실행한 결과는 없으므로 통과로 간주하지 않는다.


## 2026-12-26 실행 경로 추적 및 검증 보강

### 1. 설정 Smoke Test의 가짜 경기 컨텍스트

기존 설정 Smoke Test는 match_start.tscn을 인스턴스화하면서 SeasonSchedule의 선택 경기와 CareerProfile이 비어 있어 다음 오류를 출력할 수 있었다.

- [MatchStart] 경기 일정 또는 커리어 프로필을 찾을 수 없습니다.

이는 설정 화면 검증에 필요하지 않은 경기 컨텍스트 누락이었다. 다음과 같이 보완했다.

- 검증 프로세스 메모리에만 FC_SEOUL vs DAEJEON_HANA, 2027 K1 R01 테스트 fixture를 주입한다.
- 테스트 커리어 프로필도 메모리에만 주입하며 파일로 저장하지 않는다.
- FC_SIM_SAFE_VERIFY=1일 때 MatchStart는 경기 화면 데이터와 라이브 설정 슬라이더까지만 구성한다.
- 이 모드에서는 네이티브 선발 미리보기 호출을 생략하고 경기 시작 버튼을 비활성화한다.
- 검증 종료 시 별도 프로세스와 격리 user-data 디렉터리가 폐기된다.

성공 로그에 SAFE_FIXTURE_INJECTED와 SAFE_VERIFY_CONTEXT_READY가 모두 있어야 테스트 컨텍스트 주입이 확인된 것이다. 이 경로는 실제 경기 시작이나 match tick을 실행하지 않는다.

### 2. 7개 설정값의 실제 전달 경로와 적용 시점

Godot 설정 저장만으로 엔진 적용이 끝나는 것은 아니다. 현재 소스 경로는 다음과 같다.

1. MatchBalanceSettings.get_native_payload()가 7개 값을 Dictionary로 복제한다.
2. FixtureMatchRunner.begin_live_fixture()가 이 Dictionary를 state_payload["__match_balance"]에 넣어 JSON으로 직렬화한다.
3. Native begin_live_fixture가 7개 필드의 숫자형/범위를 검사하고 LiveMatchBalance로 변환한다.
4. LiveMatchBalanceGuard가 경기 세션 생성과 각 live advance 범위에서 엔진 override를 활성화한다.
5. 각 엔진 getter를 다시 읽어 [MatchBalanceApplied] / [MatchBalanceTickApplied]에 기록한다.
6. Guard가 범위를 벗어날 때 모든 override를 기본 상태로 복원한다.

| 설정 | 엔진 소비 지점 | 적용 시점 / 실제 역할 |
|---|---|---|
| shot_bar_base | ShotBarPopulation::base() → ForwardShot::threshold() | 경기 시작 시 세션 생성 및 각 live advance. 슈팅 의향과 비교하는 기준 막대 전체 높이를 조정한다. 슈팅 정확도/선방률은 변경하지 않는다. |
| shot_settle_ms | ShotBarPopulation::fc_sim_live_shot_settle_ms() → ForwardShot::situational() | 경기 시계가 설정 시간에 도달하기 전 situational appetite에 0.55 + 0.45 × progress 보정을 적용한다. 0이면 초반 안정화 보정이 없다. |
| box_approach | BoxMovement::approach() | 공격 진행도가 해당 값에 도달할 때 박스 점유 선수의 접근/스테이징 단계가 시작된다. 값을 높이면 시작이 늦어진다. |
| box_strike | BoxMovement::strike() | 접근 단계가 마무리/도착 단계로 넘어가는 공격 진행도 기준이다. 값을 높이면 마무리 위치 도달이 늦어진다. |
| evasion_offset | MarkerEvasion::max_offset() | 마커 회피 목표점에 곱해지는 최대 공간 오프셋의 크기다. |
| evasion_edge | MarkerEvasion::edge_spread() | 공격수와 마커의 능력 차이가 경합 edge에 반영되는 폭이다. 최종 edge는 0.5 + (mover - holder) × edge_spread를 0.05~0.95로 제한한다. |
| marking_read_span | MarkerEvasion::read_span() | 수비수의 마킹 읽기/예측 지연 폭을 결정한다. MarkerEvasion의 read-span override로 전달된다. |

경기 중 변경은 Godot에서 값을 저장한 뒤 update_live_fixture_balance를 호출한다. Native는 세션의 다음 advance 적용용 설정을 갱신하고 LIVE_MATCH_BALANCE_UPDATED를 반환한다. 다음 advance_live_fixture에서 이전 슈팅 진단 구간을 PRE_BALANCE_UPDATE로 닫고, 진단 카운터만 초기화한 다음 새 7개 값을 getter로 읽어 MatchBalanceTickApplied를 출력하고 그 advance에 적용한다. 선수/공/경기 시계는 초기화하지 않는다.

### 3. Appetite와 Threshold의 실제 판정식

현재 판정은 다음 두 값을 계산해 비교한다.

- Appetite: urge ^ discernment × boldness × situational × desire × shot_history
- Threshold: max((shape × (shot_bar_base / 0.520) × population), (0.20 × (shot_bar_base / 0.520) × population))
- shape = 0.520 + spread × 0.24 - range_ease
- population = clamp(1 + (양 팀 평균 attacking_quality - 0.638) × population_slope, min_scale, max_scale)

Appetite가 Threshold 이상이면 Shoot다. 미달이면 더 좋은 위치의 동료가 있을 때 Pass, 제한된 상황에서 유효한 패스 출구가 있을 때 Pass, 나머지는 Hold다. 따라서 hold_after_roll은 골키퍼 선방이나 슈팅 정확도 문제가 아니라 슈팅 선택 비교에서 탈락하고 패스 조건도 충족하지 못한 결과다.

추가로 중요한 구현 특성:

- spread/threshold는 선수 ID와 해당 소유권 시작 tick을 이용해 possession 단위로 고정된다. 같은 선수가 공을 계속 소유하는 동안 매 tick마다 새 확률을 다시 뽑는 구조가 아니다.
- shot_settle_ms는 Appetite의 situational 구성 요소를 경기 초반에 낮추는 값이다.
- shot_bar_base는 Threshold를 조절하는 값이다. 값을 낮추면 Shoot 판정이 더 자주 통과할 수 있지만, 슈팅 정확도나 xG를 직접 높이지 않는다.
- ForwardShotOpportunityTrace는 개별 소유권의 appetite/threshold 구성요소와 gap을 추적한다. ForwardShotOpportunityBand는 거리대별 고유 기회 수, Shoot/Pass/Hold, threshold 통과 기회, 평균 appetite/threshold/gap을 요약한다.
- ForwardShotDecisionDiag의 roll 횟수는 판정 평가 횟수다. 고유 possession 수와 동일하다고 해석하면 안 된다.

이전 로그의 155 roll 도달 / 2 승인 / 153 Hold는 비교 지점이 슈팅 정확도나 골키퍼가 아니라 Appetite-Threshold 및 이후 Pass/Hold 분기임을 확인해 준다. 다만 그 로그에는 경기 중 설정 변경 전후가 합산되어 있으므로 새 값의 효과를 판정하는 기준 데이터로 사용하지 않는다. 이후에는 PRE_BALANCE_UPDATE와 FINAL_WHISTLE 구간을 분리해 비교한다.

### 4. 검증 범위와 남은 확인

- [x] 설정 Smoke Test에 격리 메모리 fixture/profile 주입 및 실제 경기 시작 차단
- [x] Smoke Test에서 7개 payload key와 기본값을 개별 확인
- [x] Native live-balance guard 테스트에서 7개 getter 적용 및 guard 종료 후 복원 확인
- [x] 7개 값의 Godot → FixtureMatchRunner → Native parse → Core setter/getter 경로 소스 추적
- [x] 경기 중 설정 변경 API의 다음 advance 적용 시점 소스 추적
- [x] Appetite/Threshold 및 Hold/Pass/Shoot 분기 소스 추적
- [ ] 사용자의 Windows 환경에서 새 안전 Smoke Test 및 native focused tests 재실행
- [ ] 실제 경기에서 시작 시 7개 MatchBalanceApplied 로그 확인
- [ ] 실제 경기 중 한 설정 변경 후 MatchBalanceUpdated → LIVE_BALANCE_UPDATE_CONFIRMED → 다음 advance의 MatchBalanceTickApplied 순서 확인
- [ ] 설정별 경기 변화량은 승인된 대표 경기 A/B 비교로 확인. 이번 Smoke Test는 경기를 실행하지 않으므로 변화량을 검증한 것으로 간주하지 않는다.

### 2026-12-26 추가 — 라이브 밸런스 변경 revision 추적

실제 경기에서 설정 변경 요청과 다음 엔진 advance 적용 로그를 동일 변경 건으로 연결하도록 Native 진단을 보강했다.

- LiveMatchEntry에 세션별 balance_revision을 추가한다. 새 라이브 세션은 revision 0에서 시작하고, 유효한 설정 변경 요청이 수락될 때마다 1씩 증가한다.
- [MatchBalanceUpdated]에 fixture_id, session_id, revision, 요청된 7개 값을 기록한다. 반환 JSON에도 fixture와 revision을 포함한다.
- 다음 advance에서 엔진 getter로 다시 읽은 7개 값을 [MatchBalanceTickApplied]에 기록하며, 같은 fixture_id/session_id/revision, 적용 당시 경기 시계, tick budget을 함께 남긴다.
- 따라서 로그에서 같은 revision의 MatchBalanceUpdated와 MatchBalanceTickApplied가 연결되는지 확인할 수 있다. 슬라이더 변경이 여러 번 다음 advance 전에 들어오면 마지막으로 수락된 revision이 적용되며, 적용 로그는 실제 엔진 readback 값을 보여준다.
- 이 계측은 값 전달·엔진 적용을 확인하기 위한 것이다. 설정값이 경기 전술/판정 결과에 미친 변화량을 증명하지는 않는다. 슈팅 전후 집계는 기존 PRE_BALANCE_UPDATE 및 FINAL_WHISTLE 구간과 함께 해석한다.

검증 상태:
- [x] Native 소스에 세션별 revision 및 요청/적용 로그 연결 추가
- [ ] 로컬 Rust focused tests 및 Release DLL 빌드
- [ ] Godot 프로젝트 스캔 및 기존 안전 설정 Smoke Test
- [ ] 실제 경기에서 동일 fixture/session/revision의 요청·적용 로그 확인
