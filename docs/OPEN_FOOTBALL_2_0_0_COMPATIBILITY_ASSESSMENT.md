# Open Football 2.0.0 Compatibility Assessment

## Scope

- FC_Sim repository: `nexthsy100/FC_Sim`
- Working branch: `upgrade/open-football-2.0.0`
- Baseline branch: `balance/match-balance`
- Baseline FC_Sim commit: `693cfd5e78dab3315c0d4f8bb8b2a3afd0ac85a4`
- Current Open Football source: tag `v2.0.0`, commit `389bcd5f7ea7a4d2c4d3b61d21c782a4132caffe`
- Previous Open Football source: tag `v1.9.330`, commit `d758679d2ab8aa1a0b7a9a57c6d37603f0423e9b`

The exact Open Football v2.0.0 vendor tree has been uploaded on the upgrade branch. The initial recursive Git-tree audit found 2,266 of 2,288 upstream blobs identical, no extra vendor files, and 22 missing loan-test TSV fixtures. Since that audit, 69 FC_Sim match-engine files whose upstream blobs are unchanged between v1.9.330 and v2.0.0 have been restored from the stable baseline, the FC-only aerial-reach test has been carried over, the queued player-action API has been reintroduced into `player.rs` and `state.rs`, and all 22 missing loan-test TSV fixtures have been restored from the exact upstream commit. The overlapping FC_Sim/upstream match-engine files still require semantic reconciliation. This document now records implementation progress, not just pre-port findings.

## Upstream version difference

The upstream comparison from `v1.9.330` to `v2.0.0` reports:

- 31 commits ahead.
- 300 changed files across the full Open Football repository.
- 44 changed paths in `src/core/src/match/`, including match calibration and engine code.
- The workspace version changes from `1.9.330` to `2.0.0`.
- Rust edition remains `2024`.

The change is not just a version-number bump. The match engine has substantial changes in ball contests and flight, interception and possession, event dispatch, player positioning and steering, defender/midfielder/forward state handling, goalkeeper movement, and team-play decisions.

## FC_Sim-specific code that must be preserved

FC_Sim's `vendor/open-football` source is a checked-in source tree used by `native/Cargo.toml` through the path dependency `../vendor/open-football/src/core`. It is not safe to replace it wholesale.

The current FC_Sim source contains APIs and implementation changes that are not present in upstream `v2.0.0`:

1. **Resumable live-match lifecycle**
   - FC_Sim's `src/core/src/match/engine/engine/run/lifecycle.rs` is 1,512 lines.
   - Upstream `v1.9.330` and `v2.0.0` lifecycle source is 926 lines and does not provide `LiveMatchSession` or `PeriodRunner`.
   - FC_Sim uses this resumable lifecycle so Godot can advance a live match in bounded steps and retrieve snapshots.

2. **Live-match public API**
   - FC_Sim exports `LiveMatchSession`, `LiveMatchSnapshot`, `LivePlayerActionError`, and `LivePlayerSnapshot` from its match engine modules.
   - Upstream `v2.0.0` does not contain these types.
   - FC_Sim's `native/src/lib.rs` directly constructs and advances `LiveMatchSession`, and serializes `LiveMatchSnapshot`.

3. **User-controlled player actions**
   - FC_Sim adds `UserActionCommand` to the player state layer and stores a pending action on `MatchPlayer`.
   - The native integration uses Pass, Shoot, and Dribble commands.
   - Upstream `v2.0.0` does not contain `UserActionCommand` or `pending_user_action`.

4. **Diagnostics and movement instrumentation**
   - FC_Sim has additional state-cycle, Passing/Running transition, keeper-shot, motion-trace, and light-tick instrumentation in files including `player/state.rs`, `player/player.rs`, and `engine/tick/driver.rs`.
   - These files also changed upstream between `v1.9.330` and `v2.0.0`, so the FC_Sim changes must be merged into the new implementation rather than copied over blindly.

5. **Match clock configuration**
   - FC_Sim's clock source explicitly uses 45 simulated minutes per half in both Debug and Release builds.
   - Upstream `v2.0.0` uses 5 minutes per half in Debug and 45 minutes in Release.
   - Preserve FC_Sim's current clock contract unless a separate, tested product decision changes it.

6. **Match module exports**
   - FC_Sim adds the live-match types and user-action integration to its public module exports.
   - These exports are required by the native GDExtension and must be restored when porting.

A direct replacement of `vendor/open-football` with upstream `v2.0.0` would therefore break the native integration at compile time and remove required live-match behavior.

## Upstream match-engine changes requiring regression review

The upstream `Match improvements` change modifies many match-engine files, including:

- Ball interception, ownership, pass blocking, possession, saves, and ball flight.
- Player movement, positioning grids, steering, and state processing.
- Defender, midfielder, forward, and goalkeeper decision paths.
- Goalkeeper motion and save/interception behavior.
- Event dispatch and match highlights.
- New and expanded tests for timing, keeper reads, defender reads, midfielder reads, landing prediction, sprint ramping, and team stance.

These changes may improve behavior, but they can also change FC_Sim's current shot volume, pass/interception rates, player movement, restart timing, and keeper behavior. Those outcomes must be tested after the custom code is ported.

## Upstream calibration evidence

The new upstream `src/core/src/match/calibration.md` documents a 200-match seeded sample:

- Goals: 2.710 per match.
- Expected goals: 2.854 per match.
- Shots: 25.925 per match.
- Pass attempts: approximately 850.317 per team per match.
- Interceptions: approximately 27.047 per team per match.

The same document identifies high pass volume, frequent interceptions, too few corners and throw-ins, long live-play time, and frequent outfield state switching as remaining discrepancies in that upstream sample. The document also cautions that event definitions differ from external data providers. These figures are upstream reference evidence, not predictions for FC_Sim's compressed match runtime.

## Compatibility decision

**Status: direct update is not safe. A controlled port is required.**

The public Open Football core surface inspected so far is broadly recognizable, but FC_Sim depends on custom APIs that upstream does not provide. Several FC_Sim patches also overlap files changed by upstream.

Recommended implementation order:

1. Keep the current `balance/match-balance` branch untouched.
2. Port upstream `v2.0.0` match-engine changes into the new upgrade branch.
3. Reapply FC_Sim live-match lifecycle, user-action, clock, and diagnostic changes on top of the new engine.
4. Resolve compile/API conflicts without removing FC_Sim behavior.
5. Run focused Rust tests and the native release build locally.
6. Run Godot 4.7.2 native runtime and project smoke checks.
7. Only after these pass, run targeted match regression checks. Do not run a full match batch unless explicitly requested.

## Verification not yet performed

- No local Rust build has been run.
- No Godot 4.7.2 runtime test has been run.
- No full match simulation has been run.
- No source replacement or merge to `main` has been performed.


## Port progress — 2026-12-27

### Source-tree audit
- Upstream revision: `389bcd5f7ea7a4d2c4d3b61d21c782a4132caffe`.
- Upstream recursive tree: 2,288 tracked files.
- Uploaded vendor tree before FC patch restoration: 2,266 files.
- Exact blob matches: 2,266.
- Extra vendor files: 0.
- Missing upstream files: 0. All 22 `src/tests/loans/*.tsv` fixture files were restored from upstream commit `389bcd5f7ea7a4d2c4d3b61d21c782a4132caffe` in upgrade-branch commit `6628a32fc60f7884fa417010ced074ce48226b40`.

### FC_Sim match-engine patch classification
Compared the stable baseline vendor tree with upstream v1.9.330 and v2.0.0:
- 110 match-engine paths contained FC_Sim changes relative to upstream v1.9.330.
- 69 paths were safe whole-file restores because the upstream v1.9.330 and v2.0.0 blobs are identical for those paths. These were restored from `balance/match-balance`.
- 1 FC-only test file, `src/core/src/match/engine/tests/home_advantage_aerial_reach_tests.rs`, was carried over.
- 40 paths overlap upstream v2.0.0 changes and must be merged function-by-function; they were not overwritten with old FC_Sim files.

### Implemented in the upgrade branch
- Restored FC_Sim resumable `LiveMatchSession` lifecycle, halftime movement/session APIs, and public match-engine exports from files unchanged upstream between v1.9.330 and v2.0.0.
- Restored FC_Sim's 45-minute clock contract in the corresponding unchanged clock files.
- Reintroduced `UserActionCommand` (Pass/Shoot/Dribble), `MatchPlayer.pending_user_action`, constructor initialization, and queued-action consumption through the existing role state machine.
- `native/Cargo.toml` continues to use the vendored core via `../vendor/open-football/src/core` with `match-logs`.

### Remaining critical merge work
- Semantic merge of the 40 overlapping files, especially ball interception/ownership/save/flight/restart, tick driver/shape, player context/events/player/state, goalkeeper decision paths, and team duties.
- Recheck all FC_Sim diagnostics and match-balance hooks; do not assume that upstream `match-logs` alone preserves every FC_Sim diagnostic. Initial inspection confirms several restart, set-piece, keeper, ball-flight, interception, and motion diagnostic hooks remain, but the exact prior `StateCycleDiag`, `PassingPathDiag`, `RunningPathDiag`, and `MatchPlayerMovementWindowDiag` output contracts have not yet been fully verified.
- Local Rust tests, native release build, Godot 4.7.2 runtime, and match-entry/halftime smoke tests remain unrun.

**No compile or runtime pass is claimed.** The baseline branch remains untouched; no merge to `main` has occurred.

### Diagnostic compatibility follow-up
- The 2.0.0 tick-driver port had reduced the FC_Sim ball-motion diagnostic call to a two-argument call even though the retained `MotionDiagnostics::note_ball` API requires position, current velocity, previous velocity, and match timestamp.
- Restored the four-argument call in the light tick and restored the corresponding ball-motion sampling in the full tick. Both call sites now match the retained diagnostic API at source level.
- This is a source inspection/fix only; Rust compilation has not yet been run, so it is not a compile-pass claim.

### FC_Sim diagnostic restoration (follow-up)
- Restored bounded `StateCycleDiag`, `PassingRunningDecisionDiag`, and `PassingRunningTransitionDiag` instrumentation in the v2.0.0 player-state resolver, retaining the v2.0.0 decision/commitment flow and user-action queue.
- Restored `KeeperShotStateTrack` using the shot-target fields available at that player-state logging site. That specific state context does not carry the old diagnostic tick/shooter pair; this does not mean the Ball-level shot provenance was removed. The Ball still exposes `last_shot_struck_tick` and `last_shot_shooter_id`, which are used by shot-resolution and keeper diagnostics.
- Restored `ShotFate` at the v2.0.0 centralized shot-fate close point. The new line reports current tick, outcome, and distance; removed legacy xG/xGOT/shooter fields are not fabricated.
- Restored bounded `HomeAdvantageSkillRefresh`, `HomeAdvantageSkillRefreshPriced`, and `HomeAdvantageSkillRefreshDone` diagnostics around the v2.0.0 skill-read refresh path.
- Source-level tag checks confirm these diagnostic families are present in the upgrade branch. `PassingPathDiag`, `RunningPathDiag`, and the player movement-window output contract still require a dedicated audit. No Rust compile/test result is claimed.


### Ball-exit diagnostic audit — 2026-12-27
- Compared the stable and upgrade versions of `ball/ball/tick.rs`.
- The v2.0.0 port retained the centralized `census_shot_fate` implementation, but omitted its call on two early-return paths: when the ball is already in the goal net and while an awaited restart remains active.
- Restored the `match-logs`-gated census call on both paths in commit `0d436086e11bfbe6f619250b72ae092bc2b49a61`. The normal live-tick path and the existing restart census-close path were left intact.
- Source-level verification confirms both calls are present. This is not a Rust compile or runtime pass.

### Player movement diagnostic gap — still open
- The stable `player/player.rs` emits `MatchPlayerMovementWindowDiag` once per player per elapsed movement window, with velocity-result, take-ball, waypoint, boundary-clamp, and route-context counters.
- The upgrade `player/player.rs` retains the older compact `MotionDiagnostics::record_window` path but does not contain the `MatchPlayerMovementWindowDiag` or `MatchPlayerMovementWindowTimeDiag` output. The associated stable-only window counters and sample collection also need a semantic port; adding only a println would be incomplete.
- The exact strings `PassingPathDiag` and `RunningPathDiag` were not found in the audited stable/upgrade `player.rs`, `state.rs`, or `native/src/lib.rs` files. Their prior output source remains unresolved; no claim is made that they are globally absent.
- Next: trace the movement-window counter producers and their call sites across the 40 overlapping engine files, then port the smallest complete instrumentation unit while retaining v2.0.0 movement behavior. In parallel, continue the ownership/restart semantic diff before attempting local compilation.

- Restored the FC_Sim restart-taker fetch/carry speed fractions in `player/state.rs`: 0.90 of conditioned sprint capability while in an outfield `TakeBall` fetch state, and 0.68 while the restart taker owns/carries the ball. In v2.0.0, `current_owner == Some(player.id)` supplies the carry signal that the stable implementation read from `restart_carrier`; the 2.0.0 goalkeeper goal-kick hurry path remains unchanged. Added focused regression tests for the role/state fractions. Commit: `e8cc4d1`. Source-level checks only; Rust tests have not been run.


### Stale-owner guard restored — 2026-12-27

- The first 2.0.0 ownership comparison exposed a missed FC_Sim safeguard: `release_missing_owner` was absent from the upgraded `process_ownership` path. The normal owner lookup later in `check_ball_ownership` is not sufficient because the in-flight shortcut can return before that scan.
- Restored the guard before the in-flight branch. If `current_owner` is no longer present in the live roster, it clears the stale owner, previous owner, matching touch/carry/possession references, ownership duration, and held-in-hands flag. It does not alter the in-flight counter.
- Carried over the focused `stale_owner_tests::missing_owner_is_released_before_in_flight_ownership_shortcut` regression test.
- Added the test as a dedicated stage in `tools/verify_open_football_2_upgrade.bat`.
- Commit: `1cc4dfbf59f5664a57b56ec7518bcfa5c08e80af`. Source change is committed; local test execution is pending.

### Ownership and restart compatibility audit — 2026-12-27

- Compared the stable and 2.0.0 versions of `ball/ball/contest/ownership.rs`, `ball/ball/restarts/awaited.rs`, `ball/ball/tick.rs`, and `engine/tick/driver.rs`.
- The central ownership flow retains the awaited-restart exclusion, missing-owner release, throw-in taker settlement, and the ownership-scan ordering. The 2.0.0 ball tick also retains the awaited-restart early-return path and its shot-fate census close. No ownership-flow regression was established by this source comparison.
- The 2.0.0 driver retains the post-`play_ball` owner refresh before event dispatch, which is required when possession changes during ball play.
- **Restart routine timing was incompatible with FC_Sim's compressed clock and has now been corrected.** The 2.0.0 upstream values (ThrowIn 1150, GoalKick 250, Corner 2100, DirectFreeKick 2400, IndirectFreeKick 1500, Penalty 6000 physics ticks) were replaced with the stable FC_Sim routine beats (56, 100, 1500, 80, 60, 4000) in commit `e2581f7255f1a81aa3255da555339688d62cea75`. This preserves the 2.0.0 awaited-taker fetch/run-up and setup progression; only the routine phase duration is returned to the 18x compressed match-clock scale. Source-level change only; no Rust test or runtime pass is claimed.
- The movement trace audit found that the stable `trace_motion` receives pre-move velocity and pre-boundary position and emits stoppage-response plus per-player movement-window diagnostics. The 2.0.0 method currently receives only context, ball position, and ball velocity; it therefore cannot reproduce the prior boundary-clamp and velocity-result evidence. The retained `motion_diag::MotionTrace` type is the same source blob in both branches, but the 2.0.0 call path no longer populates the full stable sample set.
- `PassingPathDiag` and `RunningPathDiag` were not found in the audited player/state/native files; their source path still needs to be located before declaring those diagnostic contracts restored.
- No Rust compile, focused test, native build, or runtime pass is claimed from this audit.


### Compressed restart routine timing port — 2026-12-27
- Restored FC_Sim's routine-phase tick durations in the 2.0.0 `PassOriginRestart::set_routine_ticks` implementation: ThrowIn 56, GoalKick 100, Corner 1500, DirectFreeKick 80, IndirectFreeKick 60, Penalty 4000.
- Kept Open Football 2.0.0's new awaited-taker movement, fetch/run-up, setup, and restart progression code unchanged. The adjustment is limited to the routine wait after the taker reaches the restart location.
- The timing comments explicitly distinguish the compressed match clock from the physical simulation tick clock.
- Commit: `e2581f7255f1a81aa3255da555339688d62cea75`. Source inspection only; focused tests and runtime verification remain pending.


### Player movement-window diagnostics restored — 2026-12-27

- Restored the stable FC_Sim `MatchPlayer::trace_motion` implementation from `balance/match-balance` into the 2.0.0 player implementation. The diagnostic module `player/diagnostics/motion_diag.rs` is byte-identical between the two branches (blob `34e15decae7b6c165575c63a9e48c1cfbaa05c0e`), so the restored function uses the existing 2.0.0 diagnostic data contract rather than introducing new fields.
- Full-AI and LOD movement paths now capture velocity immediately before `move_to` and position immediately before boundary resolution, then pass both samples to `trace_motion`.
- Restored per-player time-window output: `MatchPlayerMovementWindowDiag`, `MatchPlayerMovementWindowTimeDiag`, and stoppage-response output `MatchStoppagePlayerResponseDiag`.
- Restored counters and raw context for handler velocity result, applied/pre-move/post-boundary velocity, boundary correction, movement integration/stall, TakeBall stationary causes, waypoint route context, ball gap, and actual match-clock window duration.
- LOD samples again explicitly mark the absence of a fresh handler velocity result and retain the applied velocity, preventing a skipped AI update from being misclassified as a new zero-velocity decision.
- Source-level checks confirm both movement call sites pass the additional samples and the three diagnostic tags are present. Rust compilation, focused tests, native release build, and runtime logging remain pending.
- Commit: `21be0a62188007fa1e718dae6450d0adf09ca824`.

### PassingPathDiag / RunningPathDiag naming audit

- Exact-string searches and the stable branch's recursive source tree did not locate these two tags in the current vendored source. They are not claimed as restored by this change. The current movement-window record provides path length, net displacement, state changes, velocity-result provenance, boundary effects, and waypoint context, but it is not a substitute for any separate historical path-specific record unless its original emission contract is located.


### Passing / Running path decision traces — 2026-12-27

- Added the previously missing exact log tags `PassingPathDiag` and `RunningPathDiag` in `player/state.rs` for Forward and Midfielder states.
- Each sample records player and match-clock time, current/requested state, state dwell ticks, whether the handler supplied a fresh velocity, handler-requested velocity, currently applied velocity, player and ball positions, current ball owner, and waypoint index/count.
- Sampling occurs on state entry, handler decision/transition ticks, and every 50 state ticks. Each player has an independent 32-record cap per trace type to avoid flooding logs.
- Existing `PassingRunningDecisionDiag` and `PassingRunningTransitionDiag` remain unchanged; the new records complement them with movement inputs and route context.
- This is instrumentation, not a gameplay behavior change. It is intended to distinguish: no handler velocity result, explicit zero velocity, momentum still applied, possession lost, and waypoint context not aligned with the player's current action.
- Source-level checks confirm both tags, per-player counters, cap, cadence, and required fields. Rust compile/tests and live-log validation remain pending.
- Commit: `a8c4912734f1ff23a3c4b6314497e2437cd5c4c1`.

### Open Football 2.0 GoalSight contract and FC_Sim diagnostic compatibility — 2026-12-27

- The 2.0.0 `GoalSight` contract is semantic, not a rename of the old FC_Sim diagnostic payload. Its fields are `angle_clarity`, `angle_quality`, `lane`, `pressure_clarity`, `corridor_clarity`, and `cover`.
- Upstream comments define the distinctions:
  - `angle_clarity`: visible goal opening against an absolute reference; it falls with distance and describes chance quality.
  - `angle_quality`: visible opening relative to the widest opening at the shooter's current distance; it describes positional quality and does not decay merely because the shot is farther away.
  - `pressure_clarity`: nearest-opponent pressure around the shooter.
  - `corridor_clarity`: bodies obstructing the line from the ball to goal.
  - `lane`: the product of pressure and corridor clarity; it describes whether the ball can be struck cleanly now.
  - `cover`: whether defenders remain between the shooter and goal, a different question from whether the immediate shot lane is clear.
- Upstream comments explicitly warn that pressure and corridor clarity must remain separate: immediate pressure can be a reason to shoot now, while a defender in the shot corridor is a reason not to shoot. Folding them into one decision input hides those opposing meanings.
- The old FC_Sim diagnostic-only values (`corridor_candidates`, `corridor_inside`, mean/nearest perpendicular distance, nearest projection/defender, strongest block/defender) were computed during the old `goal_sight` opponent scan. They are not members of the 2.0.0 `GoalSight` API. They must not be reconstructed from `lane` or `corridor_clarity`, because those aggregate values do not contain enough information to recover counts, distances, or defender identities.
- `blind_reason` was also removed from the 2.0.0 `GoalSight` contract. The shot-decision diagnostic now records an angle-specific rejection only when `angle_quality` confirms that gate; other zero-lane rejections are counted as aggregate/other rather than falsely attributed to pressure.
- Compatibility edits preserve the 2.0.0 gameplay decision values and remove only stale diagnostic field reads. The per-defender corridor census is now restored as `match-logs`-gated diagnostic-only fields on `GoalSight`; the original 2.0.0 decision values and calculations are unchanged.
- Restored `[FC_Sim][GoalSightCorridorDiag]` sampling every 128 non-blind `goal_sight` evaluations. It reports candidate/inside counts, mean and nearest perpendicular distance, nearest projection and defender ID, and strongest block and defender ID. Candidate and block measurements are collected from the same opponent scan that already computes `corridor_clarity`; no second scan or decision input was added.
- Synthetic `blind()` and `wide_open()` sights initialize the diagnostic fields with neutral sentinels (`nearest_perp=-1`, IDs/counts/strength zero). A focused regression test covers those sentinels.
- Local verification is still required: `cargo test --locked --manifest-path vendor/open-football/src/core/Cargo.toml --lib --features match-logs goal_sight_corridor_diag_tests`, followed by `tools\verify_open_football_2_upgrade.bat`.
- Additional compile-compatibility repairs in this batch:
  - Goal-site diagnostics no longer read removed per-shot census fields from `Ball`; they retain scorer, last-shot, and last-touch identifiers/ticks.
  - The movement trace call now passes pre-move velocity and pre-boundary position, matching the restored `trace_motion` signature.
  - The skill-refresh diagnostic reads the current crowd value directly instead of calling the removed `SkillBands::crowd_multiplier()` method.
- Commits: `797a1c53a6082899d840d5f5da70efa461d6d23f`, `718df1c254382d14c8004627a5b1d1040a2c4ac8`, `6574e1fb413140d5ae23307f88944d75b5d2629e`, `3d8a4fd7f2ad84b958e90c5b431dcf91d091836a`.
- These are source-level compatibility repairs only. No Rust compile, focused test, native release build, Godot project scan, or DLL runtime pass is claimed until the local verification script succeeds.

## FC_Sim live box-staging API restoration (2026-12-27)

The Open Football 2.0.0 port initially retained the FC_Sim native bridge and regression tests that call `BoxMovement::set_fc_sim_live_box_staging`, `fc_sim_live_box_approach`, and `fc_sim_live_box_strike`, but the corresponding implementation had not been carried into the 2.0.0 `box_movement.rs`. This caused the native live-balance scope test to fail at compile time (E0599).

Restored the existing FC_Sim behavior from `balance/match-balance` without changing the 2.0.0 staging formula or defaults:
- Thread-local approach/strike overrides, isolated per match thread.
- Approach accepted only in 0.40..=0.48; strike accepted only in 0.65..=0.85; non-finite/out-of-range/None clears the respective override.
- The getters use the live override when present and otherwise retain the 2.0.0 `OF_BOX_APPROACH` / `OF_BOX_STRIKE` environment fallback and defaults (0.48 / 0.65).
- Existing box-staging regression test remains in place.

Source restoration is committed as `fe216186f0232b54ea6fcec6b1ff500386918398`. Local Rust/native/Godot verification is still pending; do not treat this source commit as a passing build.


## First semantic audit batch: ball contests and restart lifecycle — 2026-12-27

Reviewed the six overlapping files in the first audit batch against `balance/match-balance` and the 2.0.0 port:

- `ball/ball/contest/ownership.rs`: found and restored the missing-owner release guard before the in-flight ownership shortcut. The regression test is `stale_owner_tests::missing_owner_is_released_before_in_flight_ownership_shortcut`.
- `ball/ball/contest/interception.rs`: retained the 2.0.0 lane snapshot (`intercept_set`), reach/height calculation and interception contest model rather than copying the older velocity-back-extrapolation logic. Restored the FC_Sim `HomeAdvantageInterception` record under `match-logs`, capped at 256 samples.
- `ball/ball/contest/possession.rs`: reviewed the 2.0.0 carry tracker transition against the controlled-owner contract. Carry starts only after the ball is actually controlled by its current owner; take-on opponents are tracked only while they are genuinely contesting the carrier. No stable-branch behavior was blindly copied.
- `ball/ball/contest/pass_block.rs`: confirmed the 2.0.0 `SkillBands` migration replaces the older `EffectiveSkill` context calls while retaining the same weighted skill inputs. The explicit `MAX_OFFSET` bound remains part of the 2.0.0 block geometry.
- `ball/ball/contest/save.rs`: retained the 2.0.0 keeper-body reach gate, reaction/seen-time readiness and contact-settle model. Restored the detailed FC_Sim `KeeperBeyondReach` diagnostic under `match-logs`, capped at 128 samples; the existing keeper census/guard counters remain in place.
- `ball/ball/restarts/awaited.rs`: confirmed restart routine values remain aligned with FC_Sim's compressed match clock (throw-in 56, goal kick 100, corner 1500, direct free kick 80, indirect free kick 60, penalty 4000 physics ticks). Retained 2.0.0's additional `RestartQuiet::WALK` check so one still-running teammate cannot be hidden by a low team-average movement value.

No further gameplay formula changes were made in this audit batch. Two diagnostic-only restorations were committed:
- Interception diagnostic: `eefcae61c0e4203bee0e415e36fee06f9c476584`.
- Keeper beyond-reach diagnostic: `f774e98636ab32d1118a38ed38742ddbc3414de2`, with atomic type qualification fix `66813349950aeee5e6e72660adf03a4c71b69115`.

This completes source review of the first six of the 40 overlapping files. The new diagnostic restorations have not yet been locally compiled or exercised; run `tools\\verify_open_football_2_upgrade.bat` before treating them as verified. The remaining 34 files still require semantic review.


### KeeperBeyondReach shot-identity correction — 2026-12-27

A follow-up review of the compile workaround found that the earlier `tick=unavailable shooter_id=unavailable` substitution was unnecessarily lossy.

- The FC_Sim-only census fields `census_shot_tick` and `census_shot_shooter_id` are absent from the 2.0.0 `Ball` structure. They were diagnostic snapshot fields, not the only source of shot identity.
- Open Football 2.0.0 retains the authoritative gameplay provenance fields `last_shot_struck_tick` and `last_shot_shooter_id` on `Ball`.
- `PlayerEventDispatcher::apply_shot_release` stamps both fields together from `ShootingEventContext` at the actual shot release. The tick comes from `context.current_tick()`; the shooter comes from `shoot_event_model.from_player_id`.
- The 2.0.0 comments state that this provenance survives touches during the shot flight and is cleared when the shot/dead-ball lifecycle ends. `save.rs` evaluates the cached shot target for that same in-flight ball.
- Corrected `[FC_Sim][KeeperBeyondReach]` to print `self.last_shot_struck_tick` and `self.last_shot_shooter_id` instead of hard-coded unavailable values. If the optional shooter provenance is unexpectedly absent, the log explicitly prints `unavailable`; it does not invent an ID.
- The 128-record process cap, remaining diagnostic fields, `KeeperGuardDiag` / `KeeperCensus` counters, and all keeper reach/save calculations are unchanged.

This is a diagnostic-only source correction. It does not restore the old four-field census snapshot or alter shot/save gameplay. Source inspection is complete; Rust compilation and runtime log validation are still pending.
