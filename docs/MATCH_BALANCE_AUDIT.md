# FC_Sim 경기 밸런스 소스 감사

대상 브랜치: `balance/match-balance`

## 분류 원칙

- **게임 설정 조절값**: 경기 판정식에 직접 연결되고, 한 값의 의미와 영향 방향을 설명할 수 있으며, 유효 범위를 검증할 수 있는 값.
- **엔진 내부 보정값**: 판정식에 실제 사용되지만 다른 상수·선수 능력치·상황값과 결합되어 있어 독립 조절 시 결과를 재보정해야 하는 값.
- **전술/선수 데이터**: 경기 중 판단 입력으로 사용되지만 전술 화면이나 선수 데이터에서 관리해야 하는 값.
- **규격/진단값**: 경기장·시간·물리 규격 또는 진단용 임계값으로, 일반 밸런스 설정에 노출하지 않는 값.

## 실제 게임 설정에 연결한 값

| 키 | 기본값 | 허용 범위 | 판정식에서의 역할 | 상태 |
|---|---:|---:|---|---|
| `shot_bar_base` | 0.820 | 0.500–1.200 | 슈팅 의향(Appetite)과 비교하는 기준선. 낮추면 슈팅 선택이 쉬워짐 | 라이브 경기 엔진 연결 |
| `shot_settle_ms` | 900,000 ms | 0–1,800,000 ms | 경기 초반 슈팅 의향 보정이 0.55에서 1.00으로 선형 회복하는 시간. 0이면 비활성화 | 라이브 경기 엔진 연결 |
| `box_approach` | 0.480 | 0.400–0.480 | 공격 전개가 이 지점에 도달하면 박스 점유 선수가 자기 구역으로 접근 시작 | 라이브 경기 엔진 연결 |
| `box_strike` | 0.650 | 0.650–0.850 | 박스 점유 선수가 마무리 위치에 도달하는 공격 전개 기준 | 라이브 경기 엔진 연결 |
| `evasion_offset` | 64.0 u | 28–64 u | 마커 회피 시 기존 이동 목표에 더하는 최대 오프셋 | 라이브 경기 엔진 연결 |
| `evasion_edge` | 0.850 | 0.500–0.850 | 공격수와 마커의 능력 차이가 오프더볼 경합에 반영되는 강도 | 라이브 경기 엔진 연결 |
| `marking_read_span` | 24.0 ticks | 14–24 ticks | 수비수의 마킹 예측 오차가 능력치 차이에 따라 벌어지는 범위 | 라이브 경기 엔진 연결 |

기본값은 Open Football 소스의 현재 기본값이다. 조절 범위는 소스 주석에 기록된 기존 A/B·캘리브레이션 실험 범위 안으로 제한했다. 초반 안정화 시간은 경기 시작 직후 슈팅 의향에 곱해지는 보정의 지속 시간을 정한다. 박스 진입 지점은 슈팅 거리 분포에, 마커 회피와 읽기 범위는 오프더볼 리셉션·공간 창출에 영향을 줄 수 있다.

슈팅 기준값 0.820은 최종 슈팅 임계값 그 자체가 아니다. 실제 판정에서는 거리 완화, 분산, 선수단 보정 및 하한이 함께 반영된다.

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
