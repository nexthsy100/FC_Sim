# Shot Outcome Lab — input contract and implementation gate

## Purpose

Extend the 661-player / 480-scenario shot-decision experiment into an outcome experiment without running a full FC_Sim match. Inputs must come from production engine state or be explicitly labelled controlled reference data; missing live context is never filled with guessed values.

## Confirmed production model and context sources

- `ShotSkillProfile::from_player` and `ShotSkillProfile::expected_xg` in `vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/skill/shot_skill.rs` are the production shooter / xG source.
- `GoalkeeperSkillProfile::from_player` and `GoalkeeperSkillProfile::save_probability` in `vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/skill/goalkeeper_skill.rs` are the production keeper / save-probability source.
- `ShootingOperationsImpl::shot_profile` reads distance, minute, player condition, pressure counts at 5u/10u, shot clarity, clear-shot state, keeper distance and set-piece context from `StateProcessingContext`.
- `ShootingEventBuilder::classify` / `open_play_kind` classify the actual strike using restart origin, rebound timing, ball height, goal distance, cutback state, opponent pressure and goal-lane raycast.
- `ShotType::xg_multiplier` distinguishes headers, volleys, one-v-ones, cutbacks, rebounds, long shots and dead balls.

## Reference fixture / goalkeeper mapping

`tools/shot_outcome_lab/build_reference_matchups.py` maps every runtime roster player to the opponent goalkeeper in that club's first scheduled 2027 fixture, using `season_schedule_2027.json` and `provisional_team_lineups_review.json`.

**Provenance warning:** the lineup file explicitly says `REVIEW_ONLY_NOT_APPLIED_TO_RUNTIME_DATABASE`, and fixture dates are provisional. The mapping is `FIRST_SCHEDULED_FIXTURE_REFERENCE_NOT_LIVE_MATCH`, not a confirmed matchday lineup or an actual keeper faced in a played match. It is a deterministic matchup anchor for controlled experiments only.

The roster/lineup audit also found two unresolved opponent-goalkeeper cases:
- `PAJU_FRONTIER`: the provisional XI uses synthetic placeholder `test_1`; the runtime roster has real GK candidates but no confirmed starter, so none is selected automatically.
- `GIMCHEON_SANGMU`: the lineup references GK `2000010877`, but that player is absent from the runtime roster and the club has no runtime GK record.

The builder retains these rows with an explicit unresolved status and an empty runtime goalkeeper ID. It does not substitute a random or highest-rated keeper. The audit reports how many corpus players are affected and keeps Outcome readiness blocked until the lineup/runtime data is resolved.

## Inputs still unavailable from static roster / fixture data

- Actual shot type at the moment of strike.
- Match-minute condition/fatigue snapshot for shooter and goalkeeper.
- Actual pressure counts within 5u and 10u.
- Shot clarity and clear-shot state from the live pitch.
- Keeper distance / position at strike.
- Shot difficulty / trajectory from shot execution.

These must be captured from a real engine state snapshot or built through a deterministic, explicitly controlled engine fixture. They must not be derived from unrelated roster values or the decision corpus's continuous pressure scalar.

## Stable opportunity join

The Rust decision replay carries each source `opportunity_key` into `shot_decision_opportunities.csv`, rejecting missing or duplicate keys. The input audit also checks uniqueness before outcome processing.

The CI workflow runs a focused `epl_reference` replay over the generated corpus and then executes `join_decision_matchups.py`. The join uses `opportunity_key` to recover the source player, then attaches the player's reference fixture and opponent-GK row. It verifies exact key coverage and never uses CSV row order. If multiple profiles are exported, the natural key is `(profile, opportunity_key)`.

The resulting `shot_outcome_joined_opportunities.csv` contains the decision result, player/team identity, fixture, opponent club, and goalkeeper identity/status. Unresolved keeper statuses remain explicit; they are not replaced with a guessed player.

## Stage 2 — strict eligibility gate (no imputation)

`tools/shot_outcome_lab/prepare_eligible_inputs.py` is the Stage 2 input gate. It joins source opportunities by `opportunity_key`, then retains only rows that satisfy all of the following:

- The decision result is `SHOOT`; PASS/hold/non-shot decisions are not Outcome attempts.
- The attacker exists in the runtime roster and has the required technical, mental and physical source attributes, plus the corpus skill snapshot.
- The reference opponent goalkeeper is explicitly resolved to a runtime-roster GK on the opposing club, with every source attribute read by `GoalkeeperSkillProfile` (goalkeeping, technical, mental and physical groups).
- Shot distance and every required shot-time input are present and valid: shot type, minute, separate shooter and goalkeeper condition, goalkeeper jadedness, 5u/10u pressure counts, shot clarity, clear-shot flag, sprint/recent-sprint flag, and shot difficulty.
- `gk_distance` is optional because `ShotSkillInputs` represents it as `Option<f32>`; it is preserved when supplied and is never invented.

Every rejected opportunity is excluded individually. The report records counts by exact exclusion reason; a missing field does not cause a fallback value to be inserted. The output keeps both runtime source attributes and the per-opportunity attacker skill snapshot so a later production adapter can respect player-skill changes.

The filter is deliberately **not** an Outcome calculator. It does not convert the 1–99 roster source scale into Open Football's native `MatchPlayer` skills, instantiate `MatchPlayer` / `StateProcessingContext`, or approximate `ShotSkillProfile` / `GoalkeeperSkillProfile`. Those operations belong to the production-profile adapter and must use the engine's native mapping and constructors. The output status therefore remains `INPUT_ELIGIBLE_PRODUCTION_PROFILE_ADAPTER_NOT_YET_RUN`.

The current controlled decision corpus does not contain the required live shot-time context fields. Consequently its eligible set is expected to be zero until those values are supplied by a real engine-state capture or a documented deterministic fixture. This is a valid exclusion result, not a failed calculation and not a reason to fill missing values. The 21 unresolved reference-GK cases are excluded only for those affected opportunities.

## Stage 2 verification

```cmd
python tools/shot_outcome_lab/prepare_eligible_inputs.py --self-test
python tools/shot_outcome_lab/prepare_eligible_inputs.py
```

The workflow uploads `Log/shot_outcome_eligible_inputs.jsonl` and `Log/shot_outcome_eligibility_report.json`. No full match simulation, Godot launch, native rebuild, or main-branch merge is performed.

## Outcome semantics

Keep expected goals (xG) separate from sampled goals. A Bernoulli draw from xG may be used only as a labelled population-conversion proxy; it is not an engine-equivalent save / block / off-target classification. A genuine engine-equivalent replay must call production shooter and goalkeeper profiles with required match context.

## Verification

```cmd
python tools/shot_player_decision_corpus.py --self-test
python tools/shot_outcome_lab/build_reference_matchups.py --self-test
python tools/shot_player_decision_corpus.py --output Log/shot_player_decision_inputs.jsonl
python tools/shot_outcome_lab/build_reference_matchups.py
python tools/shot_outcome_lab/audit_inputs.py
```

Missing live context is reported as `OUTCOME_READY=NO` / `BLOCKED`, not disguised as successful outcome simulation. No full match simulation, Godot launch, native rebuild, or main-branch merge is performed.
