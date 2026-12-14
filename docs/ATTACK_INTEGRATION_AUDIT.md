# Open Football 공격 전개 연결 감사

## 조사 범위

- FC_Sim 브랜치: `main`
- Open Football submodule pin: `3e0766d26cab3bf959e1e5d5b5c2307ba545ed14`
- 조사 대상: `native/src/lib.rs`, `scripts/main.gd`, `scripts/match_view.gd` 및 pinned Open Football의 경기 엔진, 전술 계획, 공격수/미드필더 상태 처리 코드.
- 이 문서는 소스 코드 호출 경로 감사 결과다. 로컬 실행이나 새 경기 로그로 런타임 동작을 검증했다는 뜻은 아니다.

## 1. Open Football에 이미 있는 공격 시스템

Pinned source에서 확인한 기존 구현:

- 팀 단위 공격 역할 배정: `teamplay/plans/attack.rs`
  - `AttackPlan::refresh`가 공격의 대상(`primary_target`), 짧은 지원(`near_support`), 뒷공간 침투자(`far_runner`), 페널티박스 네 구역(`BoxSlot`), 잔류 수비(`rest_defence`)를 배정한다.
  - `WidePlan`과 연계해 측면 폭 유지 및 오버랩 역할을 다룬다.
- 전술 상태 갱신: `engine/tick/shape.rs`
  - `TeamTacticalState::refresh` 직후 `AttackPlan::refresh` 및 `DefensivePlan::refresh`를 같은 전술 갱신 주기에 호출한다.
- 경기 중 갱신 주기: `engine/run/lifecycle.rs`
  - 일반 구간 25틱, 전환 구간 10틱 간격으로 전술 갱신하도록 상수를 둔다.
- 공격수 상태: `player/strategies/forwarders/states/`
  - `running`, `running_in_behind`, `creating_space`, `passing`, `dribbling`, `crossing`, `cross_receiving`, `shooting`, `finishing`, `holding_width`, `holding_shape` 등.
  - `ForwardRunningState::process`는 스냅샷 슈팅, 재순환, 근거리 슈팅, 더 좋은 동료의 슈팅 기회, 컷백, 패스, 열린 경로, 원투, 포스트 플레이, 압박 대응 등의 기존 판단 흐름을 순서대로 평가한다.
  - `ForwardShootingState`는 중앙 `ShotDecision` 결과를 존중하며 승인된 슈팅을 임의로 다시 거부하지 않는다.
- 미드필더 상태: `player/strategies/midfielders/states/`
  - `attack_supporting`, `running`, `creating_space`, `passing`, `dribbling`, `crossing`, `distance_shooting`, `switching_play` 등.
  - `MidfielderAttackSupportingState`는 AttackPlan이 배정한 박스 슬롯 또는 뒷공간 침투 임무를 수행한다.
- 관측/진단:
  - `ForwardCensus`, `MidfielderCensus`가 공격수의 역할·침투·상태와 미드필더의 공격 가담·전진 움직임을 계측한다.
  - FC_Sim의 `match-logs` 기능은 이미 활성화되어 있다.

## 2. FC_Sim에서 실제로 호출하는 범위

현재 `native/src/lib.rs`의 `simulate_demo_match_data()`는 다음을 실행한다.

1. `ForwardCensus::reset()`, `MidfielderCensus::reset()`
2. 가상 선수 22명을 생성한다.
3. 양 팀 모두 `MatchTacticType::T442`로 고정된 `MatchSquad`를 만든다.
4. `FootballEngine::<840, 545>::play_with_config(home, away, config)`를 호출한다.
5. 경기 결과, 위치 프레임, 경기 이벤트, 슈팅/득점 통계 및 공격 Census를 Godot으로 반환한다.

따라서 이 경로는 Open Football의 단순한 이동 데모가 아니라 실제 `FootballEngine` 경기 실행 경로를 호출한다. 전술 갱신, AttackPlan 배정, 선수 상태 머신 및 공/패스/슈팅 판정은 Open Football 코어의 경기 루프 안에서 처리된다. FC_Sim이 공격 결정을 GDScript에서 별도로 구현하거나 대체하는 코드는 현재 확인되지 않았다.

## 3. 현재 확인된 연결 제한 및 미완료 항목

| 항목 | 현재 상태 | 의미 |
|---|---|---|
| Open Football 경기 엔진 호출 | 연결됨 | `play_with_config`로 전체 경기 실행 |
| AttackPlan / DefensivePlan 갱신 | 코어 내부 호출 | FC_Sim에서 별도 호출할 필요 없음 |
| 공격수·미드필더 상태 머신 | 코어 내부 처리 | GDScript에서 중복 구현하지 않음 |
| Forward/Midfielder Census | 연결됨 | 경기 종료 후 집계치를 로그로 출력 |
| 실제 FC_Sim 선수 DB 전달 | 미연결 | 현재는 `Demo{id}` 가상 선수 22명 |
| FC_Sim 팀 전술/포메이션 전달 | 미연결 | 양 팀 모두 T442 고정 |
| FC_Sim의 선수별 역할/포지션 전달 | 미연결 | 테스트용 11개 포지션 배열 사용 |
| 세부 공격 이벤트와 역할별 프레임 연결 | 부분 연결 | 현재는 전체 이벤트·위치·요약 Census 중심 |

중요한 결론: 지금 확인된 가장 큰 연결 공백은 공격 알고리즘 자체가 아니라 **실제 게임의 선수·포메이션·전술 데이터를 Open Football의 `MatchSquad`로 구성해 전달하는 어댑터**다. 현 상태의 경기 로그는 엔진 기능을 확인하는 가상 T442 테스트이지, 실제 팀 전술이 반영된 경기라고 해석하면 안 된다.

## 4. 구현 원칙 및 다음 작업 순서

1. Open Football의 기존 공격 상태 머신과 계획 배정은 그대로 유지한다. 기존 기능을 FC_Sim에 복제하지 않는다.
2. 먼저 실제 선수 데이터 → Open Football `Player` / `MatchPlayer` / `MatchSquad` 변환 경로를 설계한다.
3. 실제 팀 포메이션과 전술을 `MatchSquad.tactics` 및 각 선수의 전술 포지션에 연결한다. 포메이션 슬롯 순서와 선수 ID/역할을 임의 추정하지 말고 upstream 생성·선발 API를 확인해 매핑한다.
4. 기존 `play_with_config` 실행 경로를 그대로 사용한다.
5. 공격 Census 및 이벤트를 역할·전술별로 해석해 실제 호출/활성 여부를 확인한다. 필요하면 코어가 제공하는 공개 진단 API를 우선 사용하고 비공개 모듈을 외부에서 import하지 않는다.
6. 기능이 실제 경기에서 유의미하게 작동하지 않는 증거가 있을 때만 upstream 로직의 원인 또는 FC_Sim 데이터 전달 오류를 수정한다.

## 5. 검증 상태

- 소스 호출 경로 확인: 완료
- 실제 선수/전술 데이터 어댑터: 미구현
- Rust 빌드 및 Godot 파싱: 이번 감사에서 실행하지 않음
- 새 경기 로그 검증: 다음 로컬 실행 후 수행

