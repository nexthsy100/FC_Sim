# FC_Sim 2027 K리그 선수 DB 이식

## 이식 범위

기존 `nexthsy100/fc`의 2027 K리그 선수 데이터 원본과 생성·검증 도구를 FC_Sim으로 가져왔습니다. 경기 시뮬레이션 코드는 이식 범위에 포함하지 않았습니다.

- K1 14개 구단 + K2 15개 구단
- 선수 698명
- 구단별 리그 편성 CSV 29행
- 선수별 영구 문자열 ID, Open Football용 고유 u32 `native_id`, 한글 표시명, 영문 원본명, 포지션, FM27 능력치, CA/PA, 출처·검증 상태 보존
- 2026 공식 선수단 교차 확인 자료는 2027 선수 데이터의 참고 근거로 보존하며, 2027 공식 명단으로 간주하지 않습니다.

## 데이터 파일

- `data/k_league_2027/fm27_korea_league_players.csv`: 선수 마스터 편집 원본. 기존 출처 번호는 `shirt_number`, 실제 게임 번호는 `runtime_shirt_number`, 적용 상태는 `runtime_shirt_number_status`, 원본 번호 출처는 `shirt_number_source_status`로 분리
- `data/k_league_2027/fm27_korea_league_club_leagues.csv`: 구단별 K1/K2 편성 편집 원본. 승격·강등은 이 파일에서 구단의 league 값만 변경합니다.
- `data/k_league_2027/fm27_korea_league_squad_staging.json`: 변환·검증 중간 데이터
- `data/k_league_2027/fm27_korea_league_team_registry.json`: 구단 ID 및 출처 레지스트리
- `data/k_league_2027/runtime_players.json`, `runtime_teams.json`: 게임과 Native 엔진이 읽는 런타임 데이터
- `data/k_league_2027/official_rosters/`: 공식 선수단 교차 확인 자료
- `data/k_league_2026/teams.json`: 기존 게임 구단 ID와 표시 메타데이터를 유지하기 위한 생성기 입력. 2026 선수 명단을 2027 선수단에 합치는 용도는 아닙니다.

## Godot 런타임 연결

`project.godot`에 `TestDatabase` Autoload를 등록했습니다. `scripts/systems/test_database.gd`는 시작 시 2027 런타임 JSON을 읽고 다음을 검사합니다.

- 스키마 버전과 시즌
- 구단 29개 및 K1 14 / K2 15 편성
- 선수 698명 및 선수 ID 중복
- 선수 소속 구단 유효성
- 한글 표시명 존재 여부

주요 API:

- `TestDatabase.get_teams(league)`
- `TestDatabase.get_team(club_id)`
- `TestDatabase.get_player(player_id)`
- `TestDatabase.get_players_for_team(club_id)`
- `TestDatabase.get_team_ids(league)`
- `TestDatabase.get_player_display_name(player)`\n\n공개 `player_id`는 원본 문자열을 그대로 보존합니다. 원본 ID 중 343개는 u32 범위를 벗어나 Open Football의 내부 선수 ID로 직접 사용할 수 없으므로, 빌더가 원본 ID의 UTF-8 FNV-1a 해시를 기반으로 충돌 없는 `native_id`를 별도 생성합니다. 엔진은 `native_id`를 사용하고 게임 데이터는 원본 `player_id`를 사용합니다. 경기 위치 JSON에도 선수 이름·등번호·포지션·원본 ID 메타데이터를 함께 내보냅니다.

Native Rust는 동일한 `runtime_players.json`과 `runtime_teams.json`을 `include_str!`로 내장합니다. CSV 원본을 변경한 뒤에는 런타임 JSON을 다시 생성하고 Native DLL도 재빌드해야 합니다. 변환기와 런타임 빌더는 원본 등번호와 게임 적용 등번호/검증 상태를 별도로 보존합니다.

## 데이터 재생성 및 감사

저장소 루트에서 아래 순서로 실행합니다.

```bash
python tools/convert_fm27_kleague_csv.py
python tools/build_fm27_runtime_database.py
python tools/audit_fm27_runtime_database.py
```

- CSV 원본을 직접 수정합니다.
- `runtime_*.json`을 수동 편집하지 않습니다.
- 변환 → 런타임 생성 → 감사 순서를 지킵니다.
- 감사 도구는 구조적 오류를 종료 코드 1로 반환합니다. 데이터 출처가 아직 불완전한 항목은 경고로 남을 수 있습니다.

## 현재 확인된 데이터 상태

FC 원본과 FC_Sim의 런타임 JSON은 같은 Git blob을 사용하고 있습니다. FC_Sim 저장소에서 확인한 구조 검증 결과:

- 선수 698명 / 구단 29개\n- Open Football 내부 ID 698개 생성 및 중복 0건, u32 범위 초과 0건
- K1 14개 / K2 15개
- 선수 ID 중복 0건 / 구단 ID 중복 0건
- 등록되지 않은 구단에 소속된 선수 0명
- 한글 표시명이 비어 있는 선수 0명
- 마스터 선수 CSV 698행 / 리그 편성 CSV 29행

현재 데이터의 미확정 사항도 그대로 보존했습니다.

- 게임 적용 등번호는 62명이 `TEMPORARY_AUTO_ASSIGNED`, 1명이 FM27 임시 번호 검증 보류, 1명이 2026 공식 명단 미확인 상태입니다. 원본 등번호의 충돌 상태는 `shirt_number_source_status`에 보존하고 게임 적용 번호는 별도 임시 번호로 처리했습니다. 23명은 2027 번호 확인 상태이며, 나머지 611명은 2026 공식 자료 기반으로 2027 확정 번호가 아닙니다. 원본 번호와 게임 적용 번호를 CSV의 별도 열로 분리해 출처 정보가 유실되지 않도록 했습니다.
- 376명은 개별 FM27 능력치가 아닌 동일 포지션 그룹 평균으로 보완된 프로필입니다.
- 공식 프로필/신체 정보가 없는 선수는 추정값으로 채우지 않았습니다.
- 파주 프런티어스는 2027 선수단의 GK가 없는 상태이므로 별도 선수단 검증이 필요합니다.

## 검증 한계

GitHub 저장소 파일 및 JSON 구조·개수·공개 ID·내부 native_id 재현성·구단 연결 검사는 확인했습니다. 이 환경에서는 Godot 4.7.1 프로젝트 실행, GDScript 런타임 로딩, Python 감사 스크립트 실행, Rust 재빌드를 수행하지 않았습니다. 따라서 실제 로컬 실행 검증은 아직 남아 있습니다.
