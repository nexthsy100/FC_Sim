# Open Football 2.0.0 Port Matrix

## Target and safety boundary

- Repository: `nexthsy100/FC_Sim`
- Working branch: `upgrade/open-football-2.0.0`
- Baseline: `balance/match-balance` at `693cfd5e78dab3315c0d4f8bb8b2a3afd0ac85a4`
- Upstream: `ZOXEXIVO/open-football` tag `v2.0.0`, commit `389bcd5f7ea7a4d2c4d3b61d21c782a4132caffe`

Do not change the baseline branch or merge to `main`. Do not replace the vendor tree wholesale. This matrix is the source-by-source plan for the controlled port.

## Exact file comparison (FC_Sim branch vs upstream v2.0.0)

Line counts and exact-line membership counts were collected from the current GitHub file contents. They are triage indicators, not a semantic diff: repeated lines and moved code can affect the counts.

| File (relative to core source) | FC_Sim lines | Upstream 2.0.0 lines | FC lines not found verbatim upstream | Upstream lines not found verbatim in FC | Port decision |
|---|---:|---:|---:|---:|---|
| `match/engine/engine/run/lifecycle.rs` | 1,512 | 926 | 563 | 79 | Highest-risk manual merge; preserve resumable session API and port upstream lifecycle changes by behavior |
| `match/mod.rs` | 179 | 177 | 2 | 2 | Small export merge; preserve FC public live-match exports and include any required upstream exports |
| `match/engine/engine/mod.rs` | 333 | 332 | 1 | 0 | Retain FC delta; verify upstream 2.0.0 internal types and module exports |
| `match/engine/engine/types/clock.rs` | 47 | 37 | 11 | 7 | Keep FC 45-minute Debug/Release clock contract; selectively port non-clock upstream additions only after inspection |
| `match/engine/player/player.rs` | 2,990 | 2,609 | 338 | 39 | High-risk semantic merge; retain FC user-action, diagnostics, and safety patches while porting upstream player changes |
| `match/engine/player/state.rs` | 2,103 | 1,653 | 400 | 107 | High-risk semantic merge; retain FC state diagnostics and merge upstream state/decision changes |

## Required FC_Sim contracts

| Contract | FC_Sim implementation | Acceptance condition |
|---|---|---|
| Resumable match lifecycle | `LiveMatchSession`, bounded `advance`, snapshots, period lifecycle | Native can advance, pause, resume, and finish a match without restarting simulation |
| Half-time handling | Explicit period boundary and resume flow | First-half completion pauses correctly; second half begins only after the existing Godot transition flow |
| Player commands | `UserActionCommand`, pending Pass/Shoot/Dribble action | Native commands compile and are consumed exactly once by the intended player |
| Native data contract | `LiveMatchSnapshot`, `LivePlayerSnapshot`, action errors | Existing GDExtension calls and serialized fields remain compatible |
| Match clock | 45 simulated minutes per half in Debug and Release | Debug and Release tests assert the same displayed/simulated 45+45 clock |
| Diagnostics | State-cycle, movement, Passing/Running, keeper, shot and end-of-match logs | Existing diagnostics remain available behind their intended features and no required end-of-match summary is lost |
| FC_Sim balance layer | Existing runtime balance overrides/settings | Defaults, ranges, live overrides, and explanations remain unchanged unless separately approved |

## Port sequence

### Phase 0 — Freeze and inventory
- Confirm the upgrade branch head and baseline commit.
- Record every FC-only file under the vendor match engine and whether upstream v2.0.0 also changed it.
- Identify native call sites for every FC-only public type and method.
- No source replacement in this phase.

### Phase 1 — Bring in upstream 2.0.0 baseline
- Update the vendored Open Football core to the exact upstream v2.0.0 source revision.
- Preserve FC_Sim's non-vendor project files and native integration.
- Record upstream revision and vendored file inventory in the repository.
- Do not change match-clock behavior to upstream Debug defaults.

### Phase 2 — Restore FC_Sim contracts
- Reintroduce the live-match lifecycle and public exports.
- Reintroduce player command plumbing.
- Reapply clock behavior and FC diagnostics.
- Resolve overlapping player, state, event, tick, and lifecycle changes as semantic merges, not whole-file copies.

### Phase 3 — Compile gates
1. Core crate compile and focused unit tests.
2. Native crate compile and native API tests.
3. Release DLL build and runtime load verification.
4. Godot 4.7.2 project launch and live-match entry smoke tests.
5. Halftime pause/reposition/resume tests.
6. Targeted match regression checks only after all prior gates pass.

No full match batch is authorized by this plan.

## Initial source-level observations

- The FC lifecycle is substantially larger than upstream and contains the resumable session implementation absent from upstream.
- `match/mod.rs` has a small but critical public-export delta.
- The FC clock intentionally differs from upstream Debug clock constants; this is a product contract, not an accidental upstream patch.
- FC player and state files contain significant non-upstream content and also overlap upstream modifications. These require careful function-level reconciliation.
- A line-count comparison alone is not enough to select code. Each conflicting function must be reviewed with its callers, data types, tests, and native bindings.

## Status

- [x] Upgrade branch and compatibility assessment exist.
- [x] Exact v2.0.0 source revision confirmed.
- [x] Initial six-file comparison completed.
- [x] Recursive upstream source-tree audit completed; all 22 upstream loan-test TSV fixtures restored in commit `6628a32f`.\n- [x] FC match-engine patch inventory classified: 69 safe restores, 40 overlapping semantic merges, 1 FC-only test.
- [x] Open Football 2.0.0 source baseline uploaded to the upgrade branch.
- [ ] FC_Sim custom APIs and diagnostics fully ported (queued player actions and GoalSight corridor census restored; remaining overlapping engine files and broader diagnostic output contracts still require audit).
- [x] Rust/native/Godot verification passed on 2026-12-27: focused Rust tests, native checks, Release DLL build, Godot 4.7.2 project scan, and DLL runtime load. No full match simulation was run.

This document records port status and verification evidence; it does not imply that the remaining semantic merges or live-match regression checks are complete.


## Implementation checkpoint — 2026-12-27

- The branch received the 69 safe FC_Sim match-engine file restores. Each selected file was copied only where its upstream v1.9.330 blob is byte-identical to upstream v2.0.0; this avoids reverting any upstream 2.0.0 change.
- The FC-only `home_advantage_aerial_reach_tests.rs` was restored.
- The FC_Sim queued action path was restored into the v2.0.0 player files: `UserActionCommand`, `pending_user_action`, both player constructors, and action consumption in `PlayerMatchState::process`.
- The remaining 40 overlapping files are intentionally not whole-file copied. Their upstream changes and FC_Sim changes need a semantic merge.
- All 22 upstream loan-test TSV fixtures have now been restored from the exact upstream v2.0.0 commit. The fixture paths are present in the current upgrade-branch tree.
- GoalSight corridor diagnostics were restored on 2026-12-27 as `match-logs`-gated fields and `[FC_Sim][GoalSightCorridorDiag]` samples; focused regression coverage was added to the upgrade verification script.
- The ownership audit found and restored the FC_Sim stale-owner release guard before the 2.0.0 in-flight ownership shortcut. A focused regression test now runs in the upgrade verification script; local verification is pending.
- Local verification of this latest change is still pending.


## Semantic audit progress — 2026-12-27

- [x] First six overlapping files reviewed against the stable FC_Sim branch: ownership, interception, possession, pass block, save, and awaited restart.
- [x] Missing-owner release guard restored with a focused regression test.
- [x] FC_Sim interception home-advantage diagnostic restored behind `match-logs`, capped at 256 samples.
- [x] FC_Sim keeper beyond-reach detail diagnostic restored behind `match-logs`, capped at 128 samples.
- [x] The 2.0.0 interception lane snapshot, possession control/carry semantics, SkillBands conversion, keeper reaction/reach model, and RestartQuiet movement guard were retained rather than overwritten with older code.
- [x] Local compile, focused tests, Native Release build, Godot 4.7.2 project scan, and Native DLL runtime-load verification passed on 2026-12-27 (`Log/open_football_2_upgrade_verify.txt`, exit code 0).
- [x] All 30 overlapping-file semantic audits completed; no unresolved source-level audit items remain (2026-12-27).
- [ ] Live-match log validation for the restored interception and keeper diagnostics; in particular, confirm numeric `tick` and `shooter_id` values in `[FC_Sim][KeeperBeyondReach]`.


## Keeper diagnostic follow-up — 2026-12-27

- The first compile repair replaced missing FC-only `census_shot_tick` / `census_shot_shooter_id` reads with `unavailable`. Review against the 2.0.0 shot-release path showed that this discarded information unnecessarily.
- 2.0.0 retains `Ball::last_shot_struck_tick` and `Ball::last_shot_shooter_id`. `PlayerEventDispatcher::apply_shot_release` writes them together from the actual `ShootingEventContext` at shot release.
- Updated `[FC_Sim][KeeperBeyondReach]` to log those real fields. The shooter is printed as `unavailable` only if the optional provenance is unexpectedly `None`; the tick is the stamped shot tick.
- No gameplay logic, keeper calculation, counter, or 128-sample cap was changed.
- This resolves the source-level identity gap. Local compile/test and a live log check remain required; do not mark verification complete until the user's `tools\\verify_open_football_2_upgrade.bat` run passes and the resulting log contains numeric `tick` and `shooter_id` values.
- Added a `KEEPER_BEYOND_REACH_DIAG_CONTRACT` stage to `tools/verify_open_football_2_upgrade.bat`; it checks that the diagnostic reads both Ball provenance fields and rejects the old hard-coded unavailable pair before the native build.


### Goal-line and restart resolution audit — 2026-12-27

Reviewed `match/engine/ball/ball/boundary/goal.rs` in three versions: the stable FC_Sim baseline, the upgrade branch, and the exact upstream Open Football v2.0.0 source.

- The upgrade file retains the upstream v2.0.0 goal/restart gameplay implementation. The line-based comparison found no upstream gameplay lines removed or rewritten in the upgrade version; the differences are FC_Sim diagnostic additions.
- Preserved upstream goal-credit decisions, own-goal/indirect-free-kick handling, in-net lifecycle, goal-kick placement, run-off handling, and corner-versus-goal-kick last-touch decision.
- The FC_Sim additions are diagnostic-only: `[FC_Sim][ShotGoal]`, stoppage-event markers, and `[RestartAwardDiag]` records for goal kicks and corners. They do not feed goal credit, restart selection, or ball/player state.
- Removed stale FC-only `census_shot_*` reads from the goal-site log and retained available shot/touch provenance (`last_shot_shooter_id`, `last_shot_struck_tick`, `last_touch_player_id`, `last_touch_tick`). This is a logging payload compatibility adjustment only.
- No gameplay change was necessary, so `goal.rs` was not modified. This is a source audit, not a new compile/runtime verification.


### Ball tick and shot-fate restart classification audit — 2026-12-27

Reviewed `match/engine/ball/ball/tick.rs` against the stable FC_Sim implementation and Open Football v2.0.0.

- Found a diagnostic classification regression in `census_shot_fate`: the upgrade branch treated `pass_origin_restart != OpenPlay` as proof that a shot had gone out of play.
- That field records the origin of the current delivery and can remain set after the restart taker releases the ball. It is not the live out-of-play state. A later open-play shot could therefore be counted as `out_of_play` instead of its actual fate.
- Corrected the diagnostic gate to `self.awaiting_restart.is_some()`, which checks whether the restart has actually been armed. Removed the now-unused `PassOriginRestart` import from this file.
- The correction changes only the `match-logs` shot-fate classification. Ball movement, ownership, interception, save, restart progression, and shot resolution are unchanged.
- Added `SHOT_FATE_RESTART_STATE_CONTRACT` to `tools\\verify_open_football_2_upgrade.bat`. It requires the armed-restart check and rejects the stale `pass_origin_restart` comparison.
- Source correction commit: `a5712dfe22995090840ea59126a076bfec370586`.
- Verification-contract commit: `691fced577552472ca2ae1d49e1c32dea604382f`.
- Follow-up verification passed on 2026-12-27: `SHOT_FATE_RESTART_STATE_CONTRACT`, focused Rust tests, native checks, Release DLL build/install/hash verification, Godot 4.7.2 project scan, and Native DLL runtime load (`status=LOADED`). No full match simulation was run. The actual in-match ShotFate outcome distribution still requires a match log.


### Tick driver audit — 2026-12-27

Reviewed `match/engine/engine/tick/driver.rs` against the stable FC_Sim branch and the exact Open Football v2.0.0 source commit.

- The upgrade branch preserves the upstream v2.0.0 gameplay phase order in both `game_tick_light` and `game_tick_inner`: ball update, pending set-piece/save-credit work, player processing, event dispatch, smother resolution, goal reset, and keeper capture remain in their upstream positions.
- The FC_Sim delta in this file is diagnostic instrumentation only: the motion diagnostic now receives ball position and match time, and player motion tracing receives pre-move velocity plus the pre-boundary-clamp position. These values are sampled under `match-logs` and do not feed movement, ownership, event, or restart decisions.
- The full-tick smother resolution and the upstream light-tick handling are retained; no FC gameplay block needed to be transplanted from the stable file.
- No source change was made. This is a source-level semantic audit only; no new compile/test/runtime verification is claimed.
- Semantic audit remaining count reduced from 32 to 31.


### Match lifecycle audit — 2026-12-27

Reviewed `match/engine/engine/run/lifecycle.rs` against the stable FC_Sim baseline and the exact Open Football v2.0.0 implementation.

- The upstream period-loop work is retained in `PeriodRunner`: dead-time handling, goal/substitution window advancement, coach evaluation, tactical refresh, live ticks, medical substitutions, substitution review/look, and period finalization remain in the same order.
- The FC_Sim `LiveMatchSession` wraps the period runner and state manager to support bounded advances, snapshots, queued user actions, and explicit half-time pause/reposition/resume. The existing `play_with_config` compatibility entry point still drains a session to completion.
- The half-time path deliberately performs the interval hook once, swaps ends once, pauses simulation while the presentation layer relocates players, then resets the period clock/ball and assigns the second-half kickoff only after the relocation gate passes. Extra-time interval handling continues through the normal state-manager finish path.
- The FC clock separates the compressed match clock (180 ms per period iteration) from the 10 ms simulation tick. The period runner checks penalty continuation against the next simulation tick after the period clock has reached its boundary; this preserves the FC clock contract rather than copying the upstream 10 ms clock expression verbatim.
- Added `bounded_advance_preserves_period_state_across_calls`, which verifies two one-iteration advances preserve the same live period runner and advance match-clock/simulation-tick counters exactly once each. Added this focused test to `tools\\verify_open_football_2_upgrade.bat`.
- No gameplay algorithm or match-balance value was changed. This is a source audit plus a new focused test; the test has not yet been run locally.
- Semantic audit remaining count reduced from 31 to 30.



### Public API, engine module, and match clock audit — 2026-12-27

Reviewed the upgrade-branch versions of `match/mod.rs`, `match/engine/engine/mod.rs`, and `match/engine/engine/types/clock.rs` against the exact upstream v2.0.0 source and the stable FC_Sim branch.

- `match/mod.rs`: the only material FC_Sim delta is the public re-export of `LiveMatchSession`, `LiveMatchSnapshot`, `LivePlayerActionError`, and `LivePlayerSnapshot`. These are required by the existing native/live-match integration and are absent from upstream because upstream does not provide the FC_Sim resumable-session API. The upstream public exports are retained.
- `engine/engine/mod.rs`: the FC_Sim delta is the matching re-export of the four live-session types from `run::lifecycle`; upstream diagnostic and type exports remain present. No missing upstream module or gameplay phase was found.
- `engine/engine/types/clock.rs`: FC_Sim intentionally fixes both Debug and Release to 45 simulated minutes per half and 15 minutes per extra-time period. Upstream's Debug-only shortened clock is incompatible with FC_Sim's match-clock contract. The FC_Sim implementation also has a focused test asserting the same values; no upstream clock behavior should be copied over.
- No source changes were required. This is a source/API contract audit, not a new compile or runtime verification.
- Semantic audit remaining count reduced from 30 to 27.


### Player runtime and state-machine audit — 2026-12-27

- Reviewed match/engine/player/player.rs and match/engine/player/state.rs in the stable FC_Sim branch, the upgrade branch, and exact upstream v2.0.0.
- player.rs: all upstream v2.0.0 function names are present in the upgrade file. The reviewed differences are FC_Sim additions: bounded home-skill refresh diagnostics, initialization of the queued user-action field, pre-move/pre-clamp motion samples, LOD-skip motion counters, and stoppage-response/motion trace detail. The player movement order remains the upstream move-then-boundary-clamp order; the added samples are diagnostic-only.
- state.rs: all upstream v2.0.0 functions are present. The FC_Sim process path consumes a queued command only when the player owns the ball, is on-pitch, and is not committed to another action; it then continues through the upstream handler, held-state, resolver, shot-reason, pending save/claim cleanup, state application, split-step, velocity, and event flow. The state-cycle and keeper/Passing/Running diagnostics are gated by match-logs.
- dead_ball_speed_ceiling retains the FC_Sim restart-taker retrieval-speed path using the v2.0.0 current_owner carrying signal. It is separate from live-play movement and avoids the old slow dead-ball shuffle for the taker; upstream goalkeeper hurry handling remains intact.
- The 2.0.0 state resolver's cycle handling, tackle cooldown, staged challenge, missed-challenge, and transition behavior remain present; the FC delta in resolve is a bounded StateCycleDiag sample.
- No source change was required. This is a function-level semantic audit; no new compile or runtime verification is claimed.
- Semantic audit remaining count reduced from 27 to 25.


### Cross resolution, tactical refresh, shootout, and clock-context audit — 2026-12-27

- Reviewed engine/resolve/cross.rs, engine/tick/shape.rs, engine/run/shootout.rs, and flow/context/clock.rs against stable FC_Sim and exact upstream v2.0.0.
- cross.rs: the cross-contest resolution path is retained. The reviewed FC/upstream expression difference adapts PlayerReach::can_head to the v2.0.0 API that accepts the Ball reference rather than a copied position; the eligibility decision remains tied to the same ball/player reach test.
- shape.rs: upstream coach evaluation, tactical plan refresh, and team-shape refresh functions are present. The only reviewed extra input is the current simulated minute supplied to the attack/defence refresh path; no additional gameplay phase or reordered refresh was found.
- shootout.rs: upstream's synchronous best-of-five and sudden-death loops are represented as a resumable one-kick-at-a-time state machine. Home/away order, per-kick RNG decision, score recording, early termination, sudden-death pairing, and the 30-round safety cap are preserved while allowing LiveMatchSession to yield between kicks. The upstream batch entry point is intentionally not copied over this resumable contract.
- flow/context/clock.rs: the FC_Sim 10 ms simulation/physics counters and separate match-clock counter are additive clock telemetry. The existing 180 ms match-clock progression and period/stoppage/goal timestamp APIs remain present; these counters do not replace match time.
- No source changes were required. This is a source-level semantic audit; no new compile or runtime verification is claimed.
- Semantic audit remaining count reduced from 25 to 21.


### Aerial contests, blocking, reach, and restart subsystem audit — 2026-12-27

- Reviewed ball/ball/contest/aerial_duel.rs, contest/block.rs, contest/reach.rs, flight/aerial.rs, restarts/restart.rs, and restarts/stall.rs against stable FC_Sim and exact upstream v2.0.0. Every upstream function name in these files is present in the upgrade version.
- Aerial duel and reach paths retain the FC_Sim SkillBands-based effective jumping input, now threaded through the v2.0.0 reach helpers with the current simulated minute. The v2.0.0 Ball-based can_head API is used by aerial delivery and cross resolution; no old position-only call remains in the audited path.
- Block resolution retains upstream outcome handling; the FC_Sim additions are bounded home-advantage block-roll/result diagnostics.
- Restart setup, arrival, hold, hand-over, and throw-in logic retain upstream v2.0.0 behavior. FC_Sim additions record stoppage/restart award and goal-kick progress diagnostics; they do not select the awarded restart or advance its state.
- The position-stall emergency release retains the upstream escape kick and protected-flight behavior. FC_Sim additionally clears controlled_by and reception so the previous player cannot retain stale touch/reception attachment after ownership is released; the focused regression test asserts those fields are cleared.
- No source changes were required. This is a source-level semantic audit; no new compile or runtime verification is claimed.
- Semantic audit remaining count reduced from 21 to 15.


### Officiating, player transition, and match-state manager audit — 2026-12-27

- Reviewed officiating/injury_stoppage.rs, officiating/management/time_wasting.rs, officiating/referee.rs, player/transition.rs, and state/manager.rs against stable FC_Sim and exact upstream v2.0.0. All upstream function names are present in the upgrade files.
- Injury stoppage converts treatment duration using the FC 180 ms match-clock increment, rather than the upstream clock constant; this keeps injury deadlines aligned with the compressed match clock.
- Time-wasting rules intentionally do not add a second hold to direct/indirect free kicks because the restart setup already enforces preparation and opponent distance. Throw-in and goal-kick time-wasting behavior remains covered by the existing FC regression tests.
- Referee foul-call logic retains upstream decision calculation and adds the FC_Sim home-referee-flat override to suppress crowd/home bias when configured. Existing penalty strictness and foul probability terms remain in place.
- Player transition adds the UserCommand source tag/color and excludes LiveMatchSession lifecycle state from player-state transition audits; it does not alter state selection or transition timing.
- State manager retains upstream runtime behavior; the extra helper is test-only. No upstream function is missing.
- No source changes were required. This is a source-level semantic audit; no new compile or runtime verification is claimed.
- Semantic audit remaining count reduced from 15 to 10.


### Goalkeeper distribution and restart behavior audit — 2026-12-27

- Reviewed goalkeeper states clearing, holding, and kicking, plus shared goal_kick.rs and release.rs against stable FC_Sim and exact upstream v2.0.0. Every upstream function name is present in the upgrade versions.
- Goalkeeper hold/release waiting calculations use the FC_Sim 180 ms match-clock increment rather than the upstream clock increment constant, so restart and time-wasting delays stay aligned with compressed match time.
- Goal-kick long/short distribution retains the FC_Sim minute-aware skill-band input while using the v2.0.0 field/grid context and opponent query APIs. The shared goal-kick run-up/release state remains present.
- Clearing and open-play distribution retain the upstream launch, reach, RNG, field-boundary, and pass-option logic. No upstream goalkeeper decision function was lost; reviewed differences are clock/API adaptations and FC_Sim minute-aware skill evaluation.
- No source changes were required. This is a source-level semantic audit; no new compile or runtime verification is claimed.
- Semantic audit remaining count reduced from 10 to 5.


### Team tactics, box arrival, and marker-evasion audit — 2026-12-27

- Reviewed teamplay/coach/stance.rs, teamplay/plans/attack.rs, teamplay/tactical/phase.rs, and shared marker_evasion.rs against stable FC_Sim and exact upstream v2.0.0. No upstream function is missing from the upgrade versions.
- Coach stance retains the upstream fixture selection path; the FC-specific delta is confined to the fixture-aware stance input. Tactical phase scheduling and phase transitions match the upstream v2.0.0 function flow; no gameplay phase was dropped or reordered.
- Attack-plan refresh and box-slot assignment retain upstream plan construction and target assignment. FC_Sim's additional box-role weights and midfield-arrival appetite are deliberately retained as its role-specific box-arrival balance layer; the forward/defender appetite remains unchanged and is covered by focused tests.
- Marker evasion retains upstream offset/edge/read-span calculation structure with FC_Sim live balance overrides for those three values. The setters/getters and round-trip test are FC-specific configuration plumbing, not replacements for upstream player decision flow.
- No source changes were required. This is a source-level semantic audit; no new compile or runtime verification is claimed.
- Semantic audit remaining count reduced from 5 to 1. The remaining high-risk file is shared forward_shot_decision.rs, which contains the FC live shot-bar/settle settings, shot-decision diagnostics, and a large overlap with upstream 2.0.0.


### Forward shot decision and live balance settings audit — 2026-12-27

- Completed the remaining high-risk audit of player/strategies/shared/players/ops/attacking/forward_shot_decision.rs against stable FC_Sim and exact upstream v2.0.0. All 314 upstream function names are present in the upgrade file; the upgrade adds 27 FC_Sim-specific helper/test functions.
- The upstream shot decision flow remains: team/player shooting permission and distance gates, goal-sight rejection, unified shot profile, range/poise calculation, appetite versus threshold, better-placed outlet pass, pressure-based release outside the penalty area, then hold. The upstream immediate-pressure release gate is retained using a single sampled boolean; it was not removed by the diagnostic additions.
- FC_Sim additions are the bounded caller/opportunity/hold/target diagnostics and the live shot-bar/settle controls. FC_SIM_SHOT_BAR takes precedence over OF_SHOT_BAR, invalid/out-of-range values fall back to the FC_Sim default, and runtime overrides remain supported. Existing round-trip tests cover the bar override and zero/positive settle windows.
- The recent-concede windows are expressed in FC_Sim match-clock ticks (333 and 250 ticks at 180 ms each), preserving approximately 60 s and 45 s of match time. The settle window remains in match-clock milliseconds. These are clock-domain adaptations, not changes to the underlying 2.0.0 shot decision ordering.
- The FC-specific shot decision diagnostics are behind match-logs. No gameplay source change was required in this audit.
- Semantic source audit remaining count reduced from 1 to 0. This closes the 30-file semantic audit list; it does not by itself certify runtime behavior or replace the pending local verification.

## Bounded runtime readiness gate — 2026-12-27

- Added `tools/verify_open_football_2_runtime_readiness.bat` on `upgrade/open-football-2.0.0`.
- The wrapper runs three existing isolated checks in sequence: native live-session creation/initial snapshot/cancel with zero ticks; engine and UI half-time transition tests using a synthetic half-time snapshot; and match-screen entry smoke verification without creating a live session.
- The wrapper sets `FC_SIM_SAFE_VERIFY=1`, checks the expected branch and Godot 4.7.2/native DLL prerequisites, collects stage output in `Log/open_football_2_runtime_readiness.txt`, and verifies explicit no-simulation success markers.
- This gate does not run a full match, advance match time, or authorize a match batch. It does not yet validate live-match diagnostic values; that still requires a separately approved short in-game session/log check.
- [x] User-run bounded runtime readiness verification and integrated/child-log inspection passed on 2026-12-27 (`Log/open_football_2_runtime_readiness.txt`, exit code 0). Verified zero-tick native session create/cancel, halftime engine/UI transition, and actual match-screen initialization with 11 positioned starters, live API availability, pre-kickoff clock/score, and no live session or simulation start (`Log/match_screen_entry_smoke.txt`, `MATCH_SCREEN_ENTRY_OK`). No full match simulation or match-clock progression was run.
- [ ] Short real in-game runtime regression check: validate live player/ball movement, possession/action command consumption, stoppage/restart progression, and halftime pause/reposition/resume using a user-started short session. Capture bounded `match-logs` diagnostics and verify no career/result persistence side effects.


### Match-screen runtime readiness follow-up — 2026-12-27

- The first bounded readiness run reached the match screen with an isolated in-memory career profile and valid scheduled fixture, but the smoke test failed because it expected `_runtime` to exist while `FC_SIM_SAFE_VERIFY=1` intentionally returned from `match_start.gd` before native runtime setup.
- The existing safe-verification behavior remains unchanged for general smoke tests: it still skips native lineup preview, disables kickoff, and creates no runtime.
- Added a narrowly scoped `FC_SIM_MATCH_SCREEN_ENTRY_VERIFY=1` opt-in for the dedicated match-screen entry test. Under this opt-in, the actual screen now creates/configures the native runtime and requests the production lineup preview while the global safe-verification flag remains enabled.
- The entry-verification mode has an explicit kickoff handler guard. The test checks native API availability, all 11 rendered starters and their position metadata, enabled pre-kickoff UI, zero live session ID, unchanged pre-kickoff clock/score, and no simulation start. It does not call begin/advance and does not save match results.
- Changes committed to `upgrade/open-football-2.0.0`: screen behavior commit `21400cbf85704ead28ddf2e1dbfca962cc12227b`; test opt-in and guard-lifetime commits `c26e48fafa71e61145bb1e4ac90b36248b3f0066` and `39a12a7e331fda2f1cd142924f37c384a7f906c6`.
- Local Godot execution of this follow-up is pending. Do not mark the bounded runtime readiness gate complete until the user reruns it and the updated child log contains `MATCH_SCREEN_ENTRY_OK`.
