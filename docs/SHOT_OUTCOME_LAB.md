# Shot Outcome Lab — input contract and implementation gate

## Purpose

Extend the 661-player / 480-scenario shot-decision experiment into an outcome experiment without running a full FC_Sim match. Inputs must come from production engine state or be explicitly labelled controlled reference data; missing live context is never filled with guessed values.

## Confirmed production model and context sources

- `ShotSkillProfile::from_player` and `ShotSkillProfile::expected_xg` in `vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/skill/shot_skill.rs` are the production shooter / xG source.
- The live shot-stopping probability is calculated by `SaveModel::save_probability` in `vendor/open-football/src/core/src/match/engine/ball/ball/contest/save.rs`, using the measured reach ratio, shot-speed penalty, contact settle, effective `gk_shot_stopping` skill, shooter threat and environment modifier. The live call site is `Ball::roll_save`; it derives these terms from `SaveReach`, ball velocity, the cached shot target, the keeper's actual `MatchPlayer`, and `context.conditions.goalkeeper_handling`. `GoalkeeperSkillProfile::save_probability(shot_difficulty)` is a separate helper and is **not** the live physics resolver.
- `ShootingOperationsImpl::shot_profile` reads distance, minute, player condition, pressure counts at 5u/10u, shot clarity, clear-shot state, keeper distance and set-piece context from `StateProcessingContext`.
- `ShootingEventBuilder::classify` / `open_play_kind` classify the actual strike using restart origin, rebound timing, ball height, goal distance, cutback state, opponent pressure and goal-lane raycast.
- `ShotType::xg_multiplier` distinguishes headers, volleys, one-v-ones, cutbacks, rebounds, long shots and dead balls.

## Average player profiles — faster population-level experiments

The primary offline experiment now uses population profiles rather than requiring every shot opportunity to be paired with one specific attacker and one specific opponent goalkeeper.

`tools/shot_outcome_lab/build_average_profiles.py` reads only the frozen runtime roster's real-player source attributes and creates separate attacker and goalkeeper populations:

- Attacker pool: all real non-GK players with the complete declared shooting/mental/physical skill set.
- Goalkeeper pool: all real GK players with the complete declared goalkeeper/technical/mental/physical skill set.
- Each population exports the attribute-wise population mean and median.
- The lower and upper cohorts are the bottom/top 25% of players ranked by the mean of domain-relevant ability fields (shooting/technical/mental/physical for attackers; shot-stopping/positioning/reaction-related fields for goalkeepers); each output attribute is then averaged within that cohort.
- Goalkeeper eccentricity is retained as a descriptive average but excluded from the ability ranking because it is a behavioural tendency, not a monotonic quality measure.
- Incomplete players are excluded and counted; no missing attribute is imputed.

This means the baseline, stronger-player and weaker-player profiles can be combined without mapping each attacker to one of the 21 unresolved provisional opponent-GK cases. Those unresolved mappings still matter for individual-player / individual-matchup analysis, but do not block population-profile construction.

**Scale boundary:** the builder exports both the original FM Blog 1–99 values and an engine-scale 1–20 version using the exact `fm_skill_from_raw` conversion already used by `tools/shot_player_skill_lab.py` / native player construction. The converted attributes are safe as skill inputs at that scale, but they are not yet a complete `MatchPlayer`: production `EffectiveSkill` condition transforms and the goalkeeper `gk_shot_stopping` composite still need a shared Rust adapter before the aggregate profile can enter `ShotOutcomeMath`. The profile builder is data aggregation, not a completed Outcome calculation.

The mean-profile result is also not identical to the average of all individual player outcomes because the production shot and save formulas are nonlinear. The lab therefore treats the mean profile as the fast baseline and upper/lower quartile cohort profiles as sensitivity experiments. It does not claim that the baseline equals the population's mean conversion rate.

The roster does not contain actual shot-time condition, pressure, trajectory, keeper reach, or SaveModel snapshots. Those context variables cannot be manufactured from player skill averages. They remain a separate live-input capture requirement; the old 317,280-row corpus is not backfilled with estimates.

## Reference fixture / goalkeeper mapping

`tools/shot_outcome_lab/build_reference_matchups.py` maps every runtime roster player to the opponent goalkeeper in that club's first scheduled 2027 fixture, using `season_schedule_2027.json` and `provisional_team_lineups_review.json`.

**Provenance warning:** the lineup file explicitly says `REVIEW_ONLY_NOT_APPLIED_TO_RUNTIME_DATABASE`, and fixture dates are provisional. The mapping is `FIRST_SCHEDULED_FIXTURE_REFERENCE_NOT_LIVE_MATCH`, not a confirmed matchday lineup or an actual keeper faced in a played match. It is a deterministic matchup anchor for controlled experiments only.

The roster/lineup audit also found two unresolved opponent-goalkeeper cases:
- `PAJU_FRONTIER`: the provisional XI uses synthetic placeholder `test_1`; the runtime roster has real GK candidates but no confirmed starter, so none is selected automatically.
- `GIMCHEON_SANGMU`: the lineup references GK `2000010877`, but that player is absent from the runtime roster and the club has no runtime GK record.

The builder retains these rows with an explicit unresolved status and an empty runtime goalkeeper ID. It does not substitute a random or highest-rated keeper. The audit reports these as individual-matchup blockers. They do not block the average attacker/goalkeeper population profiles described above.

## Inputs still unavailable from static roster / fixture data

- Actual shot type at the moment of strike.
- Match-minute condition/fatigue snapshot for shooter and goalkeeper.
- Actual pressure counts within 5u and 10u.
- Shot clarity and clear-shot state from the live pitch.
- Keeper distance / position at strike.
- Live save-model terms from the actual shot trajectory and keeper reach calculation.

Post-shot facts `on_target` and `blocked` are not pre-shot eligibility inputs. They are optional outcome facts, preserved separately when a trajectory/block resolver has supplied them. They must not be fabricated or required to calculate the conditional xG/save probabilities.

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
- Shot distance and every required shot-time input are present and valid: shot type, minute, separate shooter and goalkeeper condition, goalkeeper jadedness, 5u/10u pressure counts, shot clarity, clear-shot flag, sprint/recent-sprint flag, and the five live SaveModel physics inputs (`reach_ratio`, `speed_penalty`, `settle`, `shooter_threat`, `environment_handling_delta`). The effective goalkeeper skill is derived from the actual `MatchPlayer` inside `evaluate_from_players`; it is not supplied as a sixth guessed CSV field. Actual `on_target` and `blocked` values are optional post-shot facts and are stored separately.
- `gk_distance` is optional because `ShotSkillInputs` represents it as `Option<f32>`; it is preserved when supplied and is never invented.

Every rejected opportunity is excluded individually. The report records counts by exact exclusion reason; a missing field does not cause a fallback value to be inserted. The output keeps both runtime source attributes and the per-opportunity attacker skill snapshot for a future offline MatchPlayer construction path. `gk_distance` remains optional because the production `ShotSkillInputs` represents it as `Option<f32>`.

The production Rust calculator now lives in `vendor/open-football/src/core/src/shot_outcome_math.rs`. Its `evaluate_from_players` entry point builds the attacker `ShotSkillProfile` and goalkeeper `gk_shot_stopping` composite directly from the live `MatchPlayer` values at the shot minute, then uses the exact live `SaveModel` probability formula. Player ability and condition changes therefore flow through the production EffectiveSkill readers. It returns production xG and conditional save/goal probabilities; Goal/Save/Block/OffTarget sampling requires actual post-shot facts where applicable. Its deterministic draw is keyed by `opportunity_key` plus experiment seed. It intentionally does not invent a single `shot_difficulty` scalar: the live resolver does not use that helper, and its real inputs are five trajectory/environment terms plus the GK composite computed from the live player.

The current controlled decision corpus does not contain the required live shot-time and save-physics snapshots. Consequently its eligible set remains zero until those values and production profile snapshots are supplied by a real engine-state capture or a documented deterministic fixture. This is a valid exclusion result, not a failed calculation and not a reason to fill missing values. The 21 unresolved reference-GK cases are excluded only for those affected opportunities.

## Stage 2 verification

```cmd
python tools/shot_outcome_lab/prepare_eligible_inputs.py --self-test
python tools/shot_outcome_lab/prepare_eligible_inputs.py
```

The workflow runs the production-core Rust Outcome unit tests and uploads `Log/shot_outcome_eligible_inputs.jsonl` and `Log/shot_outcome_eligibility_report.json`. No full match simulation, Godot launch, native rebuild, or main-branch merge is performed.

## Live observation capture and average extraction

The production match path now emits structured `match-logs` observations without changing the save decision or consuming additional random numbers:

- `SHOT_OUTCOME_INPUT`: one record for each accepted shot, keyed by `shooter_id:actual_strike_tick`. The key now uses the same `context.current_tick()` stored in `Ball::last_shot_struck_tick`; the earlier queued `ShootingEventContext.tick` is retained separately as `event_tick` and is never used as the cross-stage join key. Includes shot type, minute, distance, shooter condition, pressure at 5u/10u/24u, shot clarity, clear-shot flag, sprint flag, goalkeeper distance, attacker skill inputs, selection/execution profile and xG. The strike snapshot also records the opposing goalkeeper's actual raw reflexes, handling, one-on-ones, aerial reach, punching, positioning, concentration, agility and strength, plus condition and jadedness.
- `SHOT_OUTCOME_SAVE`: the actual SaveModel physics inputs and draw, including goalkeeper ID, condition, jadedness, effective handling/reflexes/concentration/punching/strength, ball speed, reach geometry, reach ratio, speed penalty, settle, goalkeeper skill composite, shooter threat and environment handling delta.
- `SHOT_OUTCOME_DEFLECTION`: the actual deflection probability, draw and result when the physics roll is beaten.
- `SHOT_OUTCOME_HANDLING`: the lapse/howler and post-contact held / safe-parry / spill probabilities and draw.
- `SHOT_OUTCOME_KEEPER_CONTACT`: the goalkeeper action actually committed by the engine (catch, scoop, punch, parry, tip, spill, block, etc.), keyed to the same shot ID.
- `SHOT_OUTCOME_CREDIT`: emitted only at the code site that actually increments the shooter's on-target / goal stat and the goalkeeper's save / shots-faced stats. `outcome=GOAL` and `outcome=SAVE` are authoritative stat credits, not predictions from the SaveModel attempt.
- `SHOT_OUTCOME_KEEPER_FACED`: records the opposing goalkeeper's actual `shots_faced` credit when a goal is conceded.
- `SHOT_OUTCOME_BLOCK_CREDIT`: emitted by the single `BallEvent::Blocked` stat dispatcher for every credited block, including both shot blocks and blocked passes. This is intentionally separate from the shot-specific `SHOT_OUTCOME_BLOCK` event so the official player `blocks` field is reconciled without double-counting.

The native extension installs a narrowly filtered `log` facade bridge for `SHOT_OUTCOME_*` records. This is required because the structured input/save/handling events use `log::info!`, while several older outcome records use direct stdout printing. The bridge emits only shot-outcome records and does not change the match RNG or decision path.

`tools/shot_outcome_lab/build_live_shot_ledger.py` scopes each event by `source_file+fixture_id+shot_id`. Fixture IDs are read from the native `[FC_Sim][MatchSetup]` marker because shot ticks restart for every match and a single batch log can contain repeated `shooter_id:struck_tick` keys. `extract_live_observations.py` uses the same composite key; it must never join SAVE and HANDLING records from different fixtures.

Goal resolution has an explicit identity-preservation rule: `Ball::clear_for_dead_ball` must not zero `last_shot_struck_tick` while `in_net` is set. The goal event is credited after the ball enters the net, and `handle_goal_event` clears shot metadata only after shooter on-target / goal and goalkeeper shots-faced credits have been emitted. This keeps GOAL_STAT_CREDIT and GOAL_CONCEDED on the exact `INPUT` shot key instead of collapsing separate goals into `shooter_id:0`.

The ledger does not create shot rows from FATE-only lifecycle records. FATE observations are retained only when another event establishes the shot (INPUT, SAVE, MISS, BLOCK, CREDIT, etc.); this prevents idle-ball `0:0` and unrelated out-of-play / timeout records from inflating shot totals. Keeper action consistency treats `SAFE_PARRY` plus committed `TIP` contact as a compatible pair: HANDLING describes the safe handling disposition, while KEEPER_CONTACT records the physical fingertip touch. Other incompatible actions such as `HELD` / `DROP` remain audit failures.

The ledger emits fixture-scoped per-player counts from explicit engine stat-credit events: shot attempts from `INPUT`, goals / on-target / saves from `CREDIT`, goalkeeper shots faced from save and conceded-goal credit events, and all official blocks from `BLOCK_CREDIT`. Shot-only block outcomes remain separate from the official total block count. These are audit counts from actual event sites, not replacements for Open Football's authoritative `PlayerMatchEndStats`. Run `tools/shot_outcome_lab/audit_live_player_stats.py` to compare event-derived counts with authoritative native player rows fixture-by-fixture. Keeper identity is resolved from actual SaveModel/contact/stat-credit events; missing IDs remain null, and disagreements between strike, SAVE, HANDLING and committed contact IDs are flagged.

`prepare_live_outcome_inputs.py` now blocks SaveModel readiness unless the actual SAVE event contains a goalkeeper ID, the shooter ID is known, the keeper's condition/jadedness and condition-scaled handling/reflexes/concentration/punching/strength snapshots are present, and SAVE/HANDLING/contact identities agree. The player-stat audit also fails on keeper-ID disagreement, a missing keeper identity for an actual goal/save, a handling/contact action mismatch, or a handling event without a committed keeper-contact event; these are reported separately from the numeric player-stat mismatch count. The Rust replay reports observed-versus-calculated SaveModel result parity, save-probability delta, xG delta, and handling-distribution probability deltas. Resolved goals / saves / blocks / off-target results without a complete SaveModel snapshot are emitted as `OBSERVED_ONLY`, not misreported as failed calculations. A shot that never entered the SaveModel contact window is also `OBSERVED_ONLY`: its missing `reach_ratio` / physics roll is not a failed input because the SaveModel never ran. Rows with an actual SaveModel event but missing required shooter or keeper inputs remain `INELIGIBLE`. It remains an audit replay and does not run or mutate a match.

The validation batch now rebuilds the native Release DLL with a new build identity (`FC_SIM_SEASON1_NATIVE_20261230_SHOT_OUTCOME_STAT_CREDIT_BRIDGE_03`), runs all Python/Rust self-tests, then runs ten real fixtures. Each run writes its match log, native result JSON, ledger, observations, replay inputs/results and audit into a unique `Log/shot_outcome_live_validation_*` folder. The runner accepts a per-run result path, so neither the earlier ten-match baseline nor prior validation outputs are overwritten. A player-stat mismatch is a failing validation exit, not a pipeline success warning.

The instrumentation itself is passive: it does not alter match decisions or start a simulation. The explicit `tools/run_shot_outcome_live_validation.bat` workflow rebuilds the native Release DLL and runs ten scheduled fixtures to collect the actual observations. Player ability averages can still be generated independently from the runtime roster.

## Actual live save resolution — important distinction

The source audit confirms that the live shot path is **not** two independent save-probability rolls. `Ball::roll_save` performs the one physics-layer save adjudication using `SaveModel::save_probability`. If the keeper makes contact, `save_handling_plan` then resolves what happens to that save: held/caught, safe parry, or spill, with handling, concentration, punching, strength, shot pace, reach stretch, weather/rebound context and lapse/appetite terms. If the physics roll is beaten, the resolver may still apply its separate deflection branch. The goalkeeper `Catching` and `Diving` states explicitly say a live shot belongs to the ball's save model and must not roll a second catch/save chance; those states gather or carry the ball after the physics resolver hands it over.

Therefore “two-stage reproduction” in this lab means (1) reproduce the live physics save/beaten adjudication and (2) reproduce the post-contact handling/deflection disposition. It does **not** mean multiplying two independent save probabilities. `ShotOutcomeMath` now calculates stage (1), the shared conditional deflection probability, and an optional expected held / safe-parry / spill / howler distribution using the same handling formula as the live resolver. It does not yet replay the exact live lapse/howler/handling random-draw sequence or produce a full sampled goalkeeper event trace. Do not label the calculator as a complete live resolver until the average-profile adapter, observed context averages, and sampled-outcome parity tests are complete.

## Shared handling calculation status

The post-contact probability decomposition now lives in `SaveModel::handling_distribution` and is called by both the live `save_handling_plan` and `ShotOutcomeMath`. The output separates catch / safe-parry / spill probabilities conditional on no lapse from the four-way population distribution conditional on a physics contact after lapse/howler risk. The conditional four-way distribution (held, safe parry, spill, howler) must sum to 1.

The offline calculator also uses the shared live deflection-probability helper and reports both conditional and overall deflection probability. It accepts handling inputs as an optional, explicit snapshot. If they are absent, `ShotOutcomeResult.handling` remains `None`; the calculator does not infer them from the keeper's rating. Invalid or non-finite handling inputs are rejected. This makes the handling formula reusable now, while actual average handling inputs still depend on the passive match-log observations described above.

The average roster profiles are currently exported on the engine 1–20 scale, but a production `ShotSkillProfile` / goalkeeper composite adapter for those aggregate profiles is still pending. Until that adapter and real context averages are complete, do not treat the offline Outcome pipeline as end-to-end ready.

## Outcome semantics

The calculator keeps xG separate from conditional goal/save probability. xG is computed by the production `ShotSkillProfile::expected_xg`; the keeper save chance is computed by the same `SaveModel::save_probability` used by the live physics resolver. Goal/Save sampling is conditional on a real on-target trajectory and non-blocked result. Block and OffTarget categories require their respective resolved facts. Missing trajectory facts produce no category; they are not inferred from the requested aim point.

## Verification

```cmd
python tools/shot_player_decision_corpus.py --self-test
python tools/shot_outcome_lab/build_reference_matchups.py --self-test
python tools/shot_player_decision_corpus.py --output Log/shot_player_decision_inputs.jsonl
python tools/shot_outcome_lab/build_reference_matchups.py
python tools/shot_outcome_lab/audit_inputs.py
```

Missing live context is reported as `OUTCOME_READY=NO` / `BLOCKED` for opportunity-level Outcome calculation. Average-profile readiness is reported separately and does not imply that an Outcome calculation has run. No full match simulation, Godot launch, native rebuild, or main-branch merge is performed.


## Stage 3 terminal-event closure and final-whistle handling

- A shot already released when a period clock reaches its boundary is allowed to finish through the normal light-physics path. The drain advances simulation/physics ticks only; it does not advance the match clock or start new player decisions. It is bounded to 401 ticks, matching the live shot-fate timeout window, and logs an explicit exhaustion diagnostic if the shot still has no terminal state.
- `FATE=keeper` is classified as `GOALKEEPER_CONTROL`, not as a save. Keeper contact/handling without a terminal `FATE` remains `UNRESOLVED`; a parry or touch alone does not prove the final shot outcome.
- `FATE=out_of_play` is classified as `OUT_OF_PLAY`. If a keeper touched the ball before it left play, the terminal out-of-play fact takes precedence over the intermediate contact.
- The Stage 3 statistical report fails if any shot remains `UNRESOLVED` or any explicit terminal outcome remains suffixed `_UNCLASSIFIED`. Missing facts are never imputed to make the gate pass.
- The live validation batch runs three disjoint 30-fixture ranges (offsets 0, 30 and 60), checks unique fixture IDs, and aggregates 90 real Open Football fixtures. SaveModel and KeeperBody coverage are reported separately.
