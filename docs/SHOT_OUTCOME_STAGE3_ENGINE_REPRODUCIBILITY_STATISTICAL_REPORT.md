# Shot Outcome 3차 엔진 대조·재현성·통계 검증 보고서

- 대상 브랜치: `upgrade/open-football-2.0.0`
- 원본 검증 묶음: `Log/shot_outcome_live_validation_23426_4727`
- 기준 입력: 10개 실제 경기 fixture, 실제 경기 로그 이벤트만 사용
- 결측 처리: 대체/추정 없음 (`imputation=none`)
- 판정: **PARTIAL_PASS** — 검증 자동화와 통계 대조는 통과했으나, 모든 슈팅의 Rust 수치 재계산 및 KeeperBody 독립 재현은 완료되지 않음.

## 1. 실제 엔진 결과 대조

| 항목 | 결과 |
|---|---:|
| 완료 경기 | 10 / 10 |
| 슈팅 | 31 |
| GOAL | 8 |
| SAVE | 3 |
| OFF_TARGET | 17 |
| BLOCK | 3 |
| Rust replay CALCULATED | 3 |
| Rust replay OBSERVED_ONLY | 28 |
| 실제 SAVE 중 SaveModel 계산 연결 | 2 / 3 |
| 실제 SAVE 중 KeeperBody 단독 관측 | 1 / 3 |
| 최종 감사 오류 | 0 |

주의: replay의 CALCULATED 3건은 전체 31개 슈팅 중 계산 자격이 있는 행의 수이며, 실제 SAVE 3건이 모두 SaveModel로 계산됐다는 뜻이 아니다. 실제 SAVE 중 2건만 SaveModel 계산에 연결됐고, 1건은 KeeperBody 단독 접촉으로 관측됐다.

## 2. 엔진 공식 선수 통계 대조

Open Football 네이티브 결과의 공식 PlayerMatchStats와 이벤트에서 재구성한 선수 통계를 대조했다.

| 항목 | 결과 |
|---|---:|
| 경기 | 10 |
| 선수 | 81 |
| 비교 값 | 486 |
| 불일치 | 0 |
| 골키퍼 ID 불일치 | 0 |
| 골키퍼 처리 행동 불일치 | 0 |

비교 필드: shots_total, shots_on_target, goals, saves, shots_faced, blocks.
이벤트 통계는 명시적 실제 이벤트만 사용했으며 누락값을 0으로 임의 보정하지 않았다. 네이티브 통계의 생략된 선수 행은 해당 추적 필드 0으로 정의된 기존 감사 정책을 적용했다.

## 3. 재현성 검증

Rust replay self-test에서 다음 항목이 PASS로 기록됐다.

- 실제 관측 outcome roll을 재사용하고 경기 RNG를 소비하지 않음.
- 관측된 SaveModel CONTACT_SAVE / BEATEN 결과를 물리 단계 범주로 매핑.
- 실제 슈팅 프로필과 SaveModel 입력으로 production ShotOutcomeMath 호출.
- xG, save probability, conditional outcome, handling distribution 출력.
- 입력이 부족한 슈팅은 OBSERVED_ONLY로 유지하고 임의 계산하지 않음.

이 결과는 계산 경로의 결정성 설계를 확인하지만, 별도 프로세스·환경에서 전체 31건을 반복 실행해 출력 해시가 동일함을 입증한 독립 반복 실험은 아니다.

## 4. 통계 해석 및 한계

31개 슈팅에서 관측된 비율은 GOAL 25.8%, SAVE 9.7%, OFF_TARGET 54.8%, BLOCK 9.7%다. 표본이 31건이고 경기 10개에 한정되므로 리그 전체의 장기 득점률·선방률이나 선수 능력치 효과로 일반화할 수 없다. 특히 SaveModel 계산이 연결된 실제 선방 표본은 2건뿐이므로, 골키퍼 능력치별 선방 확률의 통계적 적합도를 판단하기에는 부족하다.

## 5. 남은 3차 종료 조건

1. KeeperBody 단독 접촉 경로의 독립 재현 계산 또는 물리 입력 완전성 검증.
2. 동일한 고정 입력 세트를 별도 반복 실행해 결과 일치(수치 허용오차 포함)를 확인하고 실행별 결과 해시를 보존.
3. SaveModel 계산 대상 확대 후 실제 관측값과 계산값의 잔차·분포를 평가. 현재 실제 SaveModel 계산 연결 선방은 2건으로 표본 부족.
4. 위 조건 충족 후 최종 PASS 보고서로 승격.

## 6. 원본 증거

- `complete_validation_audit.json`: 전체 10경기 감사 PASS, 오류 0.
- `live_player_stats_audit.json`: 486개 공식 통계 비교, 불일치 0.
- `live_calculation_inputs.jsonl` 및 `live_calculation_results.jsonl`: 31개 fixture-scoped 입력/결과.
- `self_tests.log`: Rust replay 및 파이프라인 단위 테스트 PASS 기록.
- `match_10.log`: 실제 경기 런타임 이벤트 원본.

**결론:** 3차의 기존 엔진 통계 대조와 계산 경로 self-test는 통과했다. 그러나 31건 중 28건이 OBSERVED_ONLY이며 SaveModel 선방 계산 표본도 2건이므로, 3차 전체를 완료 처리하지 않는다. 현재 상태는 PARTIAL_PASS다.


## 7. 3차 일괄 보강 작업 (코드 반영, 로컬 실행 대기)

기존 보고서의 미완료 조건을 줄이기 위해 다음 코드를 추가했다.

### 재현성 반복 실행
- `run_shot_outcome_live_validation.bat`가 동일한 `live_calculation_inputs.jsonl`을 Rust replay에 두 번 전달한다.
- 두 결과 파일을 `fc /b`로 바이트 단위 비교한다.
- 불일치하면 검증을 즉시 실패 처리한다.
- 이 검사는 경기 RNG를 다시 소비하지 않고, 고정 입력에서 계산 파이프라인의 반복 일치 여부를 확인한다.

### KeeperBody 물리 재현
- 엔진 로그에 충돌 직전 공 위치·속도 벡터, 접촉점, 접촉 법선, step 진행률, cushion, 충돌 후 공 위치·속도 벡터를 기록하도록 했다.
- `prepare_live_outcome_inputs.py`가 이 물리 스냅샷을 입력 JSONL에 보존한다.
- Rust replay는 새 SaveModel 확률을 만들지 않고, 엔진의 `KeeperBody::rebound`와 동일한 production 함수를 캡처 입력으로 재실행한다.
- 위치 및 속도 벡터 오차 허용치는 각각의 벡터 노름 기준 `0.0002`로 설정했다.
- 완료 감사는 실제 KeeperBody 선방에 대해 replay 결과가 `MATCH`인지 검사한다.
- 독립 단위 테스트 `captured_body_contact_replays_the_exact_production_rebound`와 기존 물리 반발 테스트를 검증 배치에 포함했다.

### 실제 계산 표본 확대
- Godot 10경기 배치 스크립트에 `--fixture-offset`을 추가했다.
- 검증 BAT는 첫 번째 인자로 fixture offset을 받는다.
- `tools\\run_shot_outcome_live_validation.bat 0`은 기존 첫 10개 fixture를 새 물리 로그 포맷으로 재실행한다.
- `tools\\run_shot_outcome_live_validation.bat 10`은 다음 10개 fixture를 별도 실행 폴더에 저장한다.
- 두 배치를 연속 실행하는 통합 진입점은 `tools\\run_shot_outcome_stage3_full_batch.bat`이다. 첫 10개와 다음 10개를 각각 독립 로그 폴더에 보존한다.
- 두 배치의 실제 SaveModel 계산 연결 수를 합산해 표본 확대 여부를 평가한다. KeeperBody-only는 별도 집계하며 SaveModel 표본에 합산하지 않는다.

### 이번 코드 반영 이후 완료 판정
코드는 브랜치에 반영했지만, Windows 로컬에서 Godot 4.7.2 / Native Release 빌드와 두 10경기 배치를 실행한 결과는 아직 제출되지 않았다. 따라서 재현성 비교, KeeperBody 실제 로그 재현, 확대된 실제 계산 표본은 **실행 검증 대기**이며 3차 최종 상태는 여전히 `PARTIAL_PASS`다.
