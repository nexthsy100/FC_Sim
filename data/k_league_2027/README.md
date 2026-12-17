# FM27 K리그 선수 마스터 데이터

## 단일 기준 데이터 계약 (2027 런타임)

이 프로젝트에서 2027 K리그 게임 플레이에 사용하는 구단·선수 데이터의 런타임 기준은 아래 두 파일로 고정합니다.

| 역할 | 기준 파일 | 사용 규칙 |
|---|---|---|
| 런타임 구단 | `runtime_teams.json` | Godot `TestDatabase`가 직접 읽는 2027 구단 데이터. 28개 구단의 이름/ID/리그/표시 정보를 공급합니다. |
| 런타임 선수 | `runtime_players.json` | Godot `TestDatabase`가 직접 읽는 2027 선수 데이터. 실제 선수 666명과 파주 임시 슬롯 18개를 포함한 684개 레코드의 구단 소속/포지션/능력치를 공급합니다. |
| 선수 편집 원본 | `fm27_korea_league_players.csv` | 선수 식별자, 기본정보, FM27 능력치의 유일한 편집 원본입니다. |
| 시즌 리그 편성 원본 | `fm27_korea_league_club_leagues.csv` | 구단별 K1/K2 배정의 유일한 편집 원본입니다. 승격·강등은 이 파일에서만 변경합니다. |
| 변환 기준/중간 산출물 | `fm27_korea_league_squad_staging.json` | CSV 변환기가 구단 ID·구단명 등 28개 구단 기본 틀을 읽은 뒤, 선수 CSV와 리그 CSV를 반영해 선수단을 다시 구성하고 덮어쓰는 중간 데이터입니다. 게임 런타임에서 직접 읽지 않습니다. |

### 런타임 로딩 경로

- `project.godot`의 `TestDatabase` 오토로드는 `scripts/systems/test_database.gd` 하나를 가리킵니다.
- `TestDatabase`의 `TEAMS_PATH`는 `res://data/k_league_2027/runtime_teams.json`입니다.
- `TestDatabase`의 `PLAYERS_PATH`는 `res://data/k_league_2027/runtime_players.json`입니다.
- 따라서 화면/시스템 스크립트는 JSON 파일을 직접 열지 않고 `TestDatabase` API를 통해 구단·선수 정보를 조회해야 합니다. 런타임 JSON을 직접 읽는 두 번째 경로를 추가하지 않습니다.

### 보조·레거시 데이터의 경계

- `data/test_db/teams.json`과 `data/test_db/players.json`은 기존 데이터 중 `NATIONAL_KOR` 국가대표팀만 프리시즌 친선전용으로 가져오는 보조 데이터입니다. 2027 K리그 구단·선수 마스터를 대체하지 않습니다.
- `data/test_db/team_types.json`은 구단 유형 분류 설정용 보조 데이터이며 선수·구단 명단 원본이 아닙니다.
- `data/k_league_2026/teams.json`은 런타임 빌더가 기존 게임 구단 ID/표시명 등 호환 메타데이터를 가져오는 2026 구단 마스터입니다. 2027 리그 배정이나 선수단의 원본이 아니며, 게임 런타임 로더가 직접 읽지 않습니다.
- `fm27_korea_league_squad_staging.json`은 변환 시 구단 기본 틀을 제공하는 기존 기준 입력이자 선수단 변환 산출물입니다. 구단 ID/구단명 기본 틀을 임의로 바꾸지 말고, 구단 추가·삭제는 팀 레지스트리/기존 구단 마스터와 함께 검증해야 합니다.
- `fm27_korea_league_team_registry.json`은 감사 도구가 구단 ID·리그 편성을 대조하는 검증용 레지스트리입니다. Godot 런타임 로더나 런타임 빌더의 직접 입력은 아닙니다.
- `data/k_league_2026/players.json` 및 기타 2026 수집 파일은 2026 자료/검증 이력으로 보존하며, 2027 K리그 런타임 선수 로딩 경로에 연결하지 않습니다.
- `data/test_db/club_colors.json`은 현재 `TestDatabase`의 로딩 경로에 연결되어 있지 않습니다. 구단 색상은 `runtime_teams.json`의 표시 메타데이터를 기준으로 합니다.

### 데이터 변경 순서

선수/리그 데이터를 수정할 때는 선수 CSV 또는 구단 리그 CSV를 편집 원본으로 수정하고, `convert_fm27_kleague_csv.py` → `build_fm27_runtime_database.py` → `audit_fm27_runtime_database.py` 순서로 변환·감사합니다. `runtime_*.json`은 생성 산출물이므로 수동 편집을 기준으로 삼지 않습니다. 구단 표시 메타데이터를 바꿀 때는 빌더가 기존 런타임 색상/엠블럼 키를 보존하는 점을 확인하고 별도 검증합니다.


## 편집 파일

- `fm27_korea_league_players.csv`: 선수별 기본정보와 FM Blog FM27 능력치. `player_id`는 실제 선수 666명 모두 저장하는 게임용 고유 ID이며, `fm_player_id`가 없는 선수도 안정적인 ID를 유지합니다. 선수 데이터의 편집 원본입니다.
- `fm27_korea_league_club_leagues.csv`: 구단별 시즌 리그 편성표. 승격·강등 때는 이 파일의 `league` 값만 바꾸면 됩니다.
- `fm27_korea_league_squad_staging.json`: CSV 두 파일을 변환한 검증·중첩형 데이터입니다.
- `runtime_teams.json`, `runtime_players.json`: 게임이 실제로 읽는 2027 시즌 런타임 데이터입니다.

## 승격·강등 반영 방법

1. `fm27_korea_league_club_leagues.csv`를 엑셀에서 엽니다.
2. 승격 구단의 `league`를 `K2`에서 `K1`로, 강등 구단은 `K1`에서 `K2`로 바꿉니다.
3. 구단마다 한 행만 수정합니다. 선수 CSV의 선수별 리그 값을 일일이 바꿀 필요가 없습니다.
4. 저장소 루트에서 아래 명령을 순서대로 실행합니다.

```bash
python tools/convert_fm27_kleague_csv.py
python tools/build_fm27_runtime_database.py
python tools/audit_fm27_runtime_database.py
```

첫 번째 명령은 구단 리그 편성표를 기준으로 모든 선수의 `league`와 구단 데이터의 리그를 함께 갱신합니다. 선수 ID, CA/PA, 개별 FM Blog 능력치, 검증 상태는 그대로 유지합니다. 두 번째 명령은 기존 게임 구단 ID 체계로 연결하고 FM27 능력치를 게임 런타임 능력치로 매핑합니다. 변환 검증에 실패하면 실행을 중단합니다.

현재 2027 프로젝트 범위는 K1 14개 구단, K2 14개 구단(총 28개)이며 선수 원본은 666명입니다. 런타임에는 파주 임시 슬롯 18개가 추가되어 총 684개 레코드입니다. 대구FC·수원FC·수원삼성블루윙즈는 K1, 김천상무는 K2 고정입니다. 승격·강등 후에는 이 구단별 리그 편성표만 수정하면 됩니다.

## 2026 공식 K리그 자료 기반 추가 교정 (2026-12-17)

공식 K리그 구단 선수단 페이지와 선수 프로필을 다시 대조해 선수 마스터의 누락된 공식 한글명·등번호 12건을 보완했습니다.

| 구단 | 선수 | 보완 내용 | 공식 근거 |
|---|---|---|---|
| 부산 아이파크 | 손석용 | 표시명 교정(손숙용 → 손석용), 99번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20170111) |
| 경남FC | 박한빈 | 6번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20160097) |
| 경남FC | 송시우 | 7번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20160058) |
| 경남FC | 한용수 | 공식 한글명 및 4번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20120007) |
| 경남FC | 박민서 | 71번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20190077) |
| 충남아산FC | 이은범 | 47번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20170043) |
| 경남FC | 한석종 | 63번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20140127) |
| 경남FC | 정충근 | 19번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20210103) |
| 경남FC | 최성진 | 4번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20210120) |
| 충남아산FC | 나임 | 84번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20260282) |
| 전남 드래곤즈 | 코리누스 | 공식 등록명 확인(등번호 미확인) | [K리그 공식 영입 발표](https://www.kleague.com/news_view.do?orderBy=seq&page=3&seq=94276&viewOption=album) |
| 김포FC | 김현훈 | 공식 한글명 및 28번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20180132) |
| 김포FC | 허동호 | 공식 한글명 및 14번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20220182) |
| 김포FC | 김채운 | 16번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20190066) |
| 김포FC | 이현일 | 9번 | [K리그 공식 선수 프로필](https://www.kleague.com/record/playerDetail.do?playerId=20170145) |
| 김포FC | 김영준 | 18번 | [K리그 공식 선수 프로필](https://portal.kleague.com/common/search/popUpPlayerDetail.do?playerDetailInfo=20230050) |
| 충남아산FC | 최희원 | 6번 및 공식 선수단 매칭 상태 | [K리그 공식 선수단](https://www.kleague.com/club/club.do?teamId=K34) |
| 충남아산FC | 정우재 | 66번 및 공식 선수단 매칭 상태 | [K리그 공식 선수단](https://www.kleague.com/club/club.do?teamId=K34) |
| 충남아산FC | 두두 나르디니 | 공식 한글명 및 4번 | [K리그 공식 선수단](https://www.kleague.com/club/club.do?teamId=K34) |
| 충남아산FC | 비티뇨 | 공식 한글명 및 39번 | [K리그 공식 선수단](https://www.kleague.com/club/club.do?teamId=K34) |

추가로 기존 공식 한글 등록명과 게임 표시명이 달랐던 5명(한석종, 정충근, 나임, 김채운, 이현일)의 표시명을 공식 한글명으로 바로잡았습니다. 이어서 한용수·박민서(경남), 이은범(충남아산)의 공식 프로필 등번호 3건을 추가 확인했습니다. 따라서 이번 변경은 등번호·공식명 보완 15건과 표시명 정정 5건, 총 25건의 CSV 교정입니다.\n\n위 번호는 공식 프로필/2026 선수단에서 확인한 과거 시즌 근거이며 2027 시즌 등록번호로 확정한 것이 아닙니다. 따라서 2027 미확정 선수의 `runtime_shirt_number` 및 임시 배정 상태는 이 변경만으로 덮어쓰지 않았습니다. 이 12건은 기존 305명 구단별 교차검증 완료 집계에 추가하지 않으며, 12개 잔여 구단 전체 감사가 완료되었다는 뜻도 아닙니다. 확인 근거가 충분하지 않은 다른 공란은 추정으로 채우지 않고 유지했습니다.

## 선수 이름 표시 규칙

- 게임 화면에 표시하는 선수 이름은 `name` 및 `display_name_ko`의 한글 값을 사용합니다. 영어 원본은 `english_name`에 보존해 향후 로컬라이즈에서 사용합니다.
- 공식 한글 등록명이 확인된 50명은 `official_name_ko`를 우선 사용합니다. 2026 공식 선수단과 이름 토큰이 구단 기준으로 유일하게 일치한 27명은 공식 선수단 한글명을 교차 참조했습니다.
- 나머지 선수도 경기 화면에 영어가 나오지 않도록 한글 음역 표시명을 생성했습니다. `name_status_ko=AUTO_TRANSLITERATED_REVIEW_REQUIRED`인 이름은 공식 등록명으로 검증된 것이 아니며, 추후 공식 명단 대조·교정 대상입니다.
- 런타임 빌더는 `display_name_ko`가 한글이 아니거나 비어 있으면 실행을 중단합니다. 선수 ID 생성은 한글 표시명이 아닌 `english_name` 원본을 기준으로 유지합니다.
## 능력치 규칙

1. FM Blog FM27에서 개별 확인한 값이 기본 능력치입니다.
2. 능력치 셀을 비워 두면, 같은 포지션 그룹의 개별 확인 선수 평균으로 채웁니다.
3. 능력치는 1~99 정수이며 GK 능력치는 GK 선수에게만 적용합니다.
4. 출처, 프로필 URL, 검증 상태를 유지합니다.
5. 포지션이 없는 선수의 누락 능력치는 포지션 평균 대신 일반 기본값 55를 사용합니다.
6. 현재 실제 선수 666명 중 322명은 개별 FM Blog 프로필 능력치 확인, 344명은 같은 포지션 그룹의 개별 확인 평균으로 보완합니다. 이 중 김천상무 27명은 FM27 구단 1군 명단에서 신원/CA/PA/포지션을 복원했고, 개별 능력치 셀은 포지션 평균으로 채웠습니다. 기존 평균값을 그대로 신뢰하지 않고, 변환 때마다 원본 확인값에서 다시 계산합니다.

## 게임 런타임 적용

`TestDatabase`는 `runtime_teams.json`과 `runtime_players.json`을 읽도록 연결되어 있습니다. 2026 공식 구단 마스터의 표시명·저장용 구단 ID 등 기존 게임 호환 정보는 유지하고, 2027 리그 편성은 구단 리그 CSV를 적용합니다. 국가대표팀은 기존 프리시즌 친선전용 데이터를 그대로 유지합니다.

FM Blog 데이터에는 공식 등번호가 포함되지 않습니다. CSV의 `shirt_number`는 출처에서 확인한 기존 번호(주로 2026 시즌)를 보존하고, 실제 게임에서 사용하는 번호는 `runtime_shirt_number`에 별도로 저장합니다. `runtime_shirt_number_status`는 게임 적용 번호의 검증 상태이며, `shirt_number_source_status`는 원본 번호의 출처 상태입니다. 2027 번호가 확인되지 않은 선수에게는 구단 내 중복이 없는 70~99 임시 번호를 적용합니다. 현재 62명은 `TEMPORARY_AUTO_ASSIGNED`, 1명은 FM27 임시 번호 검증 보류, 1명은 2026 공식 명단 미확인 상태입니다. 23명은 2027 구단 발표 등으로 번호가 확인됐고, 나머지 611명은 2026 공식 자료 기반 번호로 2027 확정 번호로 간주하지 않습니다. 원본 자료에 남은 번호 충돌은 `shirt_number_source_status`에 보존하고, 게임 적용 번호는 중복 없는 임시 번호로 분리했습니다.

현재 FM27 2027 명단에는 파주 프런티어스의 골키퍼가 0명입니다. K리그 공식 구단 페이지의 2026 시즌 선수단에는 파주 GK 등번호 1·13·21·91 선수가 표시되지만, 이 자료는 2026 시즌 명단입니다. 파주 구단은 2026-11-13 공식 입장문에서 2027 선수단 구성·계약 준비가 지연되고 있다고 밝혔고, 연맹의 2027 참가자격 재심의 가능성도 언급했습니다. 따라서 2026 GK를 2027 잔류 선수로 추정해 추가하지 않았습니다. 2027 소속이 확인될 때까지 해당 팀 로스터 검증은 실패 상태로 유지합니다. 출처: [K리그 파주 구단 선수단(2026)](https://www.kleague.com/club/club.do?teamId=K40), [파주 구단의 2027 시즌 준비 관련 공식 입장(2026-11-13)](https://www.kleague.com/news_view.do?orderBy=seq&seq=96808&viewOption=album).

2026-12-05 기준 K리그 공식 선수 프로필과 FM27 선수 영문명이 정확히 하나로 일치하고 구단도 일치한 50명은 생년월일·신장·체중·공식 선수 ID·한국어 이름·공식 국적·공식 프로필 URL을 별도 출처 필드로 보완했습니다. 영문 이름은 공백/하이픈 제거 방식과 토큰 순서 정규화 방식을 함께 대조하되, 양쪽 데이터에서 유일하고 구단도 일치하는 경우만 반영했습니다. 이 정보는 인적 정보 보완용이며, 2026 시즌 등번호는 2027 데이터에 잘못 반영되지 않도록 가져오지 않았습니다. 이 중 FM Blog 국적이 비어 있던 3명은 공식 프로필에서 확인된 한국 국적을 보완했습니다. FM Blog와 2026 공식 프로필 국적이 다른 2명은 원본 FM Blog 값을 자동 덮어쓰지 않고 출처 차이로 남겨 둡니다. 나머지 선수의 누락 인적 정보는 추정하지 않고 공란으로 유지합니다.

현재 데이터 품질 미완료 항목:
- 2026 공식 구단 선수단 대조 적용: 대전하나시티즌 25명, 김천상무 21명, 강원FC 16명, 부천FC1995 10명, 서울 이랜드 10명, 광주FC 9명, 대구FC 12명, 인천유나이티드 5명, FC서울 후이즈 1명, 천안시티FC 25명, 충북청주FC 21명, 전북현대모터스 26명, 울산 HD FC 26명, 포항 스틸러스 20명, 제주SK FC 24명, FC안양 27명, 수원삼성블루윙즈 27명 등 총 305명의 FM27 마스터 매칭 선수에 대해 한글 등록명·2026 공식 등번호를 교차검증했습니다. 적용 내역은 `official_rosters/*_2026_crosscheck.json`에 보관하며 원본 번호와 게임 적용 번호는 별도 열로 관리합니다. 런타임 선수단 전체에서 구단 내 게임 등번호 중복은 0건이며, 2026 번호를 2027 확정 번호로 취급하지 않습니다. 구단별 교차검증 자료는 `official_rosters/*_2026_crosscheck.json`에 보관합니다. 대전 공식 명단 40명 중 FM27 마스터와 매칭되지 않은 15명은 임의로 추가하지 않았습니다. 나머지 구단의 이름·등번호 검증 상태는 개별 교차검증 자료 및 CSV의 상태 필드를 기준으로 관리하며, 2027 시즌 확정 정보로 간주하지 않습니다.
- FM Blog 원본 player ID가 없는 334명도 CSV에 게임용 `player_id`를 영구 저장해 실제 선수 666명 전체의 ID 중복과 재생성 변동을 방지합니다.
- 생년월일/체중은 각 648명, 신장은 645명, 공식 K리그 선수 ID/공식 한글 등록명은 각 648명, 국적은 69명 정보가 비어 있습니다. 확인되지 않은 정보를 추정해 채우지 않습니다.
- 수원FC는 2026 공식 K리그 선수단 페이지에서 등번호 29가 복수 선수에 표시되어 FM27 마스터의 29번 선수와 단일 대응을 확정할 수 없어 교차검증 완료 구단에서 제외했습니다. 공식 페이지의 번호/선수 표기를 재확인한 뒤 별도 반영합니다.
- 파주 프런티어스는 FM27 2027 명단의 GK가 0명입니다. 2026 공식 구단 페이지에는 GK가 표시되지만, 2027 잔류 여부가 확인되지 않아 가져오지 않았습니다. 해당 팀 로스터 검증은 통과할 수 없습니다.
- 런타임 구단 기본색 28개는 2026 홈 필드 유니폼 기준입니다. 2027 시즌 공식 색상 근거는 아직 없고, 보조색/강조색은 28개 구단 모두 미확정입니다.
- 28개 구단에 `emblem_key` 참조는 있으나 해당 키에 대응하는 구단 엠블럼 이미지 파일은 저장소에서 확인되지 않았습니다.
- 위 미완료 데이터는 `python tools/audit_fm27_runtime_database.py`에서 경고/오류로 보고하며, 실제 2027 출처가 확인되기 전까지 완료로 처리하지 않습니다.


### 2027 김천상무 복원 및 승격 제한

- FM Blog FM27 김천상무 1군 명단 27명을 복원했습니다. 원본 구단 페이지: https://www.footballmanagerblog.org/database/fm27/clubs/106809-gimcheon-sangmu
- FM Blog 명단 기준 2 GK / 9 DF / 9 MF / 7 FW입니다. 개별 프로필 속성값을 직접 전사하지 않은 27명은 검증된 동일 포지션 그룹 평균으로 능력치를 채웠으며, 상태를 `ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES`로 구분합니다. 개별 값이 확인되면 CSV에서 갱신할 수 있습니다.
- 김천상무의 K리그 공식 구단 ID는 K35이며, 2027 런타임 구단 ID는 `GIMCHEON_SANGMU`로 고정합니다. 공식 구단 페이지: https://www.kleague.com/club/club.do?teamId=K35
- 김천상무는 K2 순위표에는 포함하지만 승격 후보에서는 제외합니다. 승격 슬롯은 순위가 높은 다음 승격 가능 구단이 순서대로 승계합니다.
- 2027 구단 수는 K1 14 / K2 14, 총 28개이며 실제 선수 원본은 666명입니다. 런타임 레코드는 파주 임시 슬롯 18개를 포함해 684개입니다.

## Paju roster data policy

The five Paju players not listed on the official club roster are retained only in
`retired_players_archive.json` and are excluded from the active master CSV,
staging roster, and runtime player database.

The 22 unfilled Paju roster slots are intentionally preserved separately in
`paju_temporary_players.json`. They are synthetic position-group placeholders,
not verified individual players. The runtime builder merges them into the game
database while keeping `is_real_player=false` and reporting them separately in
the runtime summary. Replace each placeholder with verified individual data
when that player's information becomes available.

Rebuild order:

1. `python tools/convert_fm27_kleague_csv.py`
2. `python tools/build_fm27_runtime_database.py`

### 2026-12-17 사용자 확인 선수 정보 추가 반영

| 구단 | 선수 | 반영 내용 | 확인 구분 |
|---|---|---|---|
| 부산 아이파크 | 이동훈 | 한글명 이동훈, 원본 등번호 2번 | 사용자 제공 정보. 공식 프로필 ID 연결은 별도 미확인. |
| 경남FC | 신승민 | 선수 레코드 유지(삭제하지 않음), 등번호 공란 유지 | 사용자 제공 확인. 등번호 추정하지 않음. |
| 김포FC | 이시헌 | 경남FC에서 김포FC로 소속 변경, 등번호 11번, 공식 한글명 이시헌 | 사용자 이적 확인 + K리그 공식 선수 프로필/김포 명단 대조. 2026 시즌 근거이며 2027 확정 아님. |

이동훈의 2번은 사용자가 제공한 등번호이며, runtime_shirt_number는 2027 게임 적용 번호와 구분해 기존 임시 배정 상태를 유지했습니다. 신승민은 삭제하지 않았으며 등번호를 임의로 채우지 않았습니다. 이시헌은 사용자 확인에 따라 구단 소속을 김포FC로 이동하고 2026 공식 자료의 11번을 반영했습니다. 2027 시즌 등록은 별도 확정 정보가 아닙니다.


### 2026-12-17 추가 사용자 확인 선수 정보

| 구단 | 선수 | 반영 내용 | 확인 구분 |
|---|---|---|---|
| 전남 드래곤즈 | 코리누스 | 원본 등번호 91번 | 사용자 제공 정보. 공식 프로필 연결은 별도 미확인. |
| 파주 프런티어FC | 김민호 | 김포FC에서 파주 프런티어FC로 소속 변경, 원본 등번호 81번 | 사용자 제공 이적·등번호 확인. 공식 프로필의 파주 81번 정보와 대조. |

두 선수의 runtime_shirt_number는 2027 게임 적용 번호이므로 이번 2026 시즌 원본 정보 갱신으로 덮어쓰지 않았습니다.


### 2026-12-17 김포FC 선수 정보 추가 반영

| 구단 | 선수 | 반영 내용 | 확인 구분 |
|---|---|---|---|
| 김포FC | 김성주 | 원본 등번호 72번 | 사용자 제공 정보. 공식 프로필 ID 연결은 별도 미확인. |
| 김포FC | 이환희 | 선수 마스터 CSV에서 삭제 | 사용자 삭제 지시 반영. |

김성주의 runtime_shirt_number는 2027 게임 적용 번호와 구분해 기존 임시 배정 상태를 유지했습니다. 이환희 삭제는 선수 CSV에 반영했으며, staging/runtime JSON은 아직 재생성하지 않았습니다.


### 2026-12-17 사용자 지시 선수 삭제

| 구단 | 선수 | 반영 내용 |
|---|---|---|
| 경남FC | 신승민 | 선수 마스터 CSV에서 삭제. 기존 유지 기록을 사용자 최신 지시에 따라 취소함. |

이 변경은 원본 CSV에 반영했으며 staging/runtime JSON은 아직 재생성하지 않았습니다.


### 2026-12-17 삭제 반영 및 재생성 주의

- 사용자 지시에 따라 경남FC 신승민과 김포FC 이환희를 선수 원본 CSV에서 삭제했습니다.
- staging JSON과 runtime 선수 JSON에서도 두 선수 ID를 제거했으며, 현재 staging은 실제 선수 666명, runtime은 실제 선수 666명 + 파주 임시 슬롯 18개 = 684개 레코드입니다.
- 주의: 이번 staging/runtime 반영은 삭제 레코드 제거와 요약 수치 조정입니다. CSV 변환기 및 런타임 빌더를 실제 실행한 완전 재생성 결과가 아닙니다. 원본 CSV와 staging 간 일부 메타데이터 차이가 남아 있어, 로컬에서 `python tools/convert_fm27_kleague_csv.py` → `python tools/build_fm27_runtime_database.py` → `python tools/audit_fm27_runtime_database.py`를 실행한 뒤 결과를 확인해야 합니다. 특히 등번호·이적·공식명 변경 사항이 staging/runtime에 완전히 동기화되었다고 간주하지 않습니다.
