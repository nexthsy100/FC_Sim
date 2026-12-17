# Open Football 공격 전개 연결 감사

## 조사 범위

- 기준 브랜치: `main`
- Open Football submodule pin: `3e0766d26cab3bf959e1e5d5b5c2307ba545ed14`
- 조사 대상: `native/src/lib.rs`, `scripts/main.gd`, `scripts/match_view.gd` 및 pinned Open Football 경기 엔진/전술/선수 상태 처리 코드
- 본 문서는 소스 호출 경로와 저장소에 기록된 검증 로그를 구분한다. 모든 전술·경기 밸런스가 검증됐다는 뜻은 아니다.

## 1. Open Football에 이미 있는 공격 시스템

Pinned source에서 확인한 기존 구현:

- 팀 단위 공격 역할 배정: `teamplay/plans/attack.rs`
  - `AttackPlan::refresh`가 공격 대상(`primary_target`), 짧은 지원(`near_support`), 뒷공간 침투자(`far_runner`), 페널티박스 구역(`BoxSlot`), 잔류 수비(`rest_defence`)를 배정한다.
  - `WidePlan`과 연계해 측면 폭과 오버랩 역할을 다룬다.
- 전술 상태 갱신: `engine/tick/shape.rs`
  - 팀 전술 상태 갱신 과정에서 공격/수비 계획을 함께 갱신한다.
- 공격수·미드필더 상태 머신:
  - 침투, 공간 창출, 패스, 드리블, 크로스, 슈팅, 공격 지원 등 기존 상태를 코어가 처리한다.
  - 슈팅 판단은 코어의 중앙 판정 흐름을 사용한다.
- 관측/진단:
  - `ForwardCensus`, `MidfielderCensus` 및 match recording을 통해 공격 역할·움직임·이벤트를 계측할 수 있다.

## 2. FC_Sim에서 실제 호출하는 경로

`native/src/lib.rs`에는 다음 경로가 있다.

1. `runtime_players.json`과 `runtime_teams.json`에서 선택한 K League 구단의 선수단을 구성한다.
2. 선수 원본 능력치를 Open Football의 선수/능력치/스쿼드 타입으로 변환한다.
3. `run_kleague_match_data()` 또는 기본 `run_demo_match_data()`에서 홈·원정 `MatchSquad`를 만든다.
4. `run_match_data()`가 `FootballEngine::play_with_config()`를 호출해 Open Football의 전체 경기 루프를 실행한다.
5. 경기 결과, 이벤트, 선수 상태 기록, 공격 Census, 선수·공 위치 샘플을 Godot에 반환하고, Godot은 JSON 파일 기반 피치 재생 화면에서 표시한다.

따라서 현재 기본 경기 데이터 경로는 가상 `Demo{id}` 선수 22명이 아니라 K League 런타임 DB에서 구성한 실제 선수 레코드를 사용한다. 공격 전개와 슈팅 판단은 Open Football 코어가 실행한다. FC_Sim GDScript에서 별도 공격 AI를 복제하는 경로는 확인되지 않았다.

## 3. 현재 연결 상태와 제한

| 항목 | 상태 | 설명 |
|---|---|---|
| Open Football 전체 경기 엔진 | 연결 | `FootballEngine::play_with_config()` 호출 |
| AttackPlan / DefensivePlan | 코어 내부 | FC_Sim이 별도 재구현하지 않음 |
| 공격수·미드필더 상태 머신 | 코어 내부 | Open Football의 기존 상태 흐름 사용 |
| K League 선수 DB | 연결 | 29개 구단·715명 데이터에서 선택 구단 선수단 구성 |
| 선수 능력치 매핑 | 검증 로그 있음 | 과거 698명 스냅샷 × 49개 필드, mismatch 0 기록 |
| 팀 포메이션 | 부분 연결 | 현재 양 팀 모두 고정 4-4-2 템플릿 |
| 구단별 전술 지시 | 미연결 | 클럽별 전술 지시를 아직 전달하지 않음 |
| 세부 포지션/역할 | 부분 연결 | broad GK/DF/MF/FW 분류를 4-4-2 슬롯에 배치 |
| 경기 데이터/피치 재생 | 연결 | 결과·이벤트·상태·250ms 위치 샘플을 파일 기반으로 재생 |
| 실시간 세션 제어 | 미구현 | 경기 중 incremental advance/query API는 없음 |

## 4. 구현 원칙

1. Open Football의 기존 공격 상태 머신, 전술 계획, 슈팅 판단을 그대로 사용한다.
2. 기존 코어 기능을 FC_Sim에 복제하지 않는다.
3. 우선 구단별 포메이션·전술·세부 역할을 정확히 `MatchSquad`에 전달한다.
4. 경기 밸런스 문제는 먼저 Census/이벤트/판정 로그로 원인을 분리한 뒤, 코어 로직 또는 데이터 어댑터 중 실제 원인이 확인된 부분만 수정한다.
5. 선수 능력치/CA·PA 변환, 포지션 적합도, 팀 전술 반영 여부는 별도 검증 항목으로 관리한다.

## 5. 검증 범위

- 소스 호출 경로: 확인
- 698명 선수 능력치 매핑: 저장소 로그에서 34,202개 필드 mismatch 0, Rust 테스트 10개 통과 확인
- Godot DB/GDExtension 로딩: 저장소 로그에서 과거 29개 구단·698명 로드 및 extension 등록 확인; 현재 715명 스냅샷의 Godot 로드는 별도 검증 필요
- 구단별 전술·포메이션의 실제 경기 반영: 미검증
- 여러 구단/시드에 대한 경기 밸런스 및 결과 검증: 별도 진행 필요
