# FC_Sim Live Match Runtime Contract

## Goal
Run one selected fixture as an incremental Open Football session. Godot renders the current authoritative engine state while the engine advances. Do not finish a match first and present its recordings as live play.

## Current verified engine boundary
- Godot currently calls OpenFootballRuntime.simulate_fixture_match_data(...).
- Native code calls FootballEngine::<840, 545>::play_with_config(...).
- play_with_config owns the complete match lifecycle and returns only after all match states finish.
- The core lifecycle creates MatchField, MatchContext, StateManager, and position recording inside the full-match call. The per-tick loop is not currently exposed as a persistent external session.
- The match-start screen previously called FixtureMatchRunner.play_matchday, which ran every fixture in the selected competition round. That is not an acceptable live-match entry point.

## Required native API
1. begin_live_fixture(fixture_id, match_date, home_club_id, away_club_id, player_states_json) -> JSON
   - Validate fixture and squads, prepare engine state once, initialize kickoff, return the first authoritative snapshot and session ID.
2. advance_live_fixture(session_id, tick_budget) -> JSON
   - Advance a bounded number of engine ticks, not a complete match. Return a snapshot after the budget or at a stoppage/decision boundary.
3. get_live_fixture_snapshot(session_id) -> JSON
   - Return match clock, period, score, ball position/owner, active player positions/states, and newly emitted events.
4. finish_live_fixture(session_id) -> JSON
   - Allowed only after the final whistle. Build and return the same canonical match result shape consumed by PlayerCareerStats and SeasonSchedule.

## Required snapshot contract
- session_id, status (LIVE_MATCH_READY, LIVE_MATCH_TICK, LIVE_MATCH_FINISHED, or explicit failure)
- match_clock_ms, period, home_score, away_score
- field_width, field_height
- ball: {x, y, z, owner_id}
- players: [{player_id, team_id, x, y, facing, state, on_pitch}]
- events: [{event_id, type, match_clock_ms, team_id, player_id, payload}]
- is_finished
- Coordinates must come from the live MatchField; Godot may scale/flip coordinates for presentation but must not invent player trajectories or outcomes.

## Session architecture work still required
- Refactor/extract the private lifecycle state into an owned session object that preserves MatchField, MatchContext, StateManager, match-position recording, and current period state between calls.
- A bounded tick-step method must reuse the existing internal tick driver and all normal match lifecycle hooks (coach evaluation, tactical refresh, medical pass, substitution review, dead-time/goal sequences, period transitions, penalty shootouts).
- Keep full-match play_with_config as a compatibility wrapper that drives the same session to completion. Avoid maintaining two divergent match engines.
- Ensure Rust session storage is safe for Godot main-thread access and rejects unknown/finished session IDs.
- Add action-input hooks only after the live session is stable; user actions must be validated against the controlled player's current state and legal action window.

## UI behavior until native support exists
- The match-start screen remains locked and explains that the current native API only returns a completed match.
- It must never fall back to simulate_fixture_match_data or play_matchday.
- No real match simulation is executed by verification.


## Source audit findings (2026-12-21)

The vendored Open Football source was inspected directly before changing the runtime:

- `engine/run/lifecycle.rs::FootballEngine::play_with_config` currently owns setup, the `StateManager`, the period loop, shootout dispatch, final result construction, and profiler reset.
- `play_inner` is the existing authoritative per-period tick driver. Each live tick runs dead-time handling, coach evaluation, tactical refresh, ball/player AI, medical checks, substitution review, and substitution-window progression in that order.
- The per-period `MatchLoopState` is currently a local variable created inside `play_inner`; its cadence counters, tick context, event collection, substitution timers, and position-recording cursor are discarded when that period returns. A persistent session must own this state across bounded calls and explicitly recreate it only at period boundaries.
- `StateManager` is already stateful and advances through first half, half time, second half, extra time, and penalty shootout. Its state and the calls to `handle_state_finish` must remain part of the same session.
- Penalty shootout is currently a discrete resolver (`run_penalty_shootout`), not a tick loop. To make every match phase interruptible, the shootout needs a resumable kick-by-kick state; it must not be hidden inside one unbounded advance call.
- `MatchField` owns the authoritative live ball and player collection. Snapshot positions must be read from these objects, not from replay recordings or interpolated trajectories.

### Implementation progress (2026-12-21, shootout continuation)

**Step 3 — penalty shootout is now resumable one kick at a time in source (not yet compile-verified).**

- Replaced the borrowed-field shootout object with an owned state object; the authoritative `MatchField` is passed into each kick operation, avoiding a self-referential session.
- Persisted best-of-five round, home/away kick phase, taker rotation, sudden-death round, pending takers, keepers and score.
- Added `Shootout::advance_one`, which executes at most one penalty kick and preserves the existing home-then-away order, early termination checks, sudden-death pair behavior and 30-pair safety cap.
- Integrated the shootout state into `LiveMatchSession`; each bounded advance can yield between kicks, and the shootout score is copied to the match context when the shootout ends.
- Removed the obsolete synchronous resolver path from the session. The ordinary `play_with_config` compatibility loop now consumes the same resumable session and shootout state.

**Still not verified:** Rust compilation, exact seeded equivalence against the old shootout implementation, regression tests, snapshot DTO, native FFI and Godot adapter. No public live API has been exposed; the match-start guard remains in place. A targeted local compile-only script is now available at `tools/verify_live_match_runtime.bat`; it runs `cargo check` for the Open Football core and native bridge, does not execute match simulation, and prints `STAGE`, `EXIT_CODE`, cause and the last 35 log lines on failure.

### Implementation progress (2026-12-21, continued)

**Step 2 — persistent match-session owner added in source (not yet compile-verified).**

- Added crate-private `LiveMatchSession<W, H>`, which owns `MatchField`, `MatchContext`, `ResultMatchPositionData`, `StateManager`, and the active `PeriodRunner`.
- Session initialization reuses the existing `prepare_match` and kickoff path, retaining the established setup and RNG order.
- `advance(tick_budget)` advances the current period runner, performs the existing state-manager boundary handling, and carries the same match objects into the next period.
- Half-time and extra-time interval states execute their existing zero-tick hooks and state transitions without creating a live tick runner.
- `play_with_config` is now a compatibility loop over `LiveMatchSession`, so the normal full-match entry point and the new incremental period runner share the same lifecycle implementation.

**Important remaining blocker:** penalty shootout still executes as one synchronous resolver inside `LiveMatchSession::advance`. The session therefore remains crate-private and must not be exposed to Godot yet. Step 3 must make the shootout resumable kick-by-kick before the session can serve the live UI. Compilation and deterministic equivalence tests have not been run.

### Implementation progress (2026-12-21)

**Step 1 — period tick runner extracted in source (not yet compile-verified).**

- `play_inner` now delegates to a `PeriodRunner<W, H>` that owns the existing `MatchLoopState`.
- `PeriodRunner::advance(..., tick_budget)` bounds period-clock iterations and retains tick parity, tactical/coach cadence, event collection, substitution/medical timers, and the position-recording cursor across calls.
- Dead-time celebration/substitution iterations count against the budget because they advance the authoritative match clock, while preserving the existing behavior of skipping live AI hooks.
- Half-time remains a zero-tick state; its interval hooks run once when the runner is created.
- The legacy `play_inner` entry point drives the runner with an effectively unbounded budget, preserving its synchronous caller contract.

**Not yet verified:** Rust compilation, deterministic equivalence, cross-period session ownership, resumable shootout, native FFI, snapshot serialization, and Godot rendering. This change does not expose a live-match API and does not unlock the match-start screen.

### Implementation sequence derived from the audit

1. Extract a period runner that owns `MatchLoopState` and advances at most N authoritative ticks while preserving the existing hook order.
2. Add a match session owner for `MatchField`, `MatchContext`, `StateManager`, position data, and the current period runner. Handle period transitions without resetting match-level state.
3. Convert the shootout resolver to resumable kick steps, preserving the existing taker selection, RNG stream, score accounting, and 30-round safety cap.
4. Make `play_with_config` a compatibility loop over the same session implementation, then add deterministic equivalence tests against the existing full-match result path.
5. Expose a narrow snapshot DTO from actual field/context state; only then bind Godot begin/advance/snapshot/finish methods and connect the renderer.

No native API or Godot screen was enabled by this audit. The match-start guard remains required until all five stages are implemented and verified.


### Implementation progress (2026-12-21, first native live-session bridge)

**Step 4b — native begin/advance/snapshot methods are now wired to the persistent core session (compile verification pending).**

- Exposed `LiveMatchSession::new` publicly so the native crate can construct the same persistent Open Football session.
- Added a Godot-main-thread session registry keyed by monotonically increasing IDs. It uses thread-local storage so the engine session does not need to satisfy cross-thread `Send/Sync` constraints.
- Added Godot methods `begin_live_fixture`, `advance_live_fixture`, and `get_live_fixture_snapshot`.
- The methods validate fixture identity/date and require the player-state payload to be a JSON object; begin builds both K League squads and initializes the seeded fixture session once.
- Advance delegates to the existing bounded core `advance(tick_budget)`; it does not call the full-match compatibility method.
- Snapshot JSON includes live ball/player coordinates and current score/clock from the core DTO. The `events` array is currently empty because an event-delta queue has not yet been implemented.

**Still incomplete:** `finish_live_fixture` and canonical result serialization, event deltas, user-action input, Godot match renderer, and end-to-end UI wiring. The match-start guard must remain locked. The new native bridge has not yet been compiled or runtime-tested; run `tools/verify_live_match_runtime.bat` after pulling. No match simulation was executed during this source change.

### Implementation progress (2026-12-21, public core snapshot DTO)

**Step 4a — the resumable session and authoritative read-only snapshot are now exposed from the Open Football core crate.**

- Made `LiveMatchSession` public with `new`, bounded `advance(tick_budget)`, `snapshot()`, and `into_result()` methods.
- Added `LiveMatchSnapshot` and `LivePlayerSnapshot` DTOs and re-exported them through `open_football_core::r#match`.
- Snapshot values are copied directly from the session's current `MatchField` and `MatchContext`: match clock, period, score, field dimensions, ball coordinates/owner, and active-field player coordinates/state/on-pitch flag.
- Player facing is currently derived from the live velocity vector; no position trajectory is generated by the UI.
- This step does **not** yet add the native Godot session registry, JSON methods, event-delta queue, user-action input, or Godot renderer. The match-start guard remains locked.
- Compile verification is pending a local run of `tools/verify_live_match_runtime.bat`; no match simulation was executed.


### Implementation progress (2026-12-21, finalization and fixture adapter)

**Step 5a — native finalization and FC_Sim fixture persistence adapter added to source.**

- The native live-session registry now retains each fixture's complete home/away player ID lists, including substitutes, alongside the persistent Open Football session.
- Added `finish_live_fixture(session_id)`. It refuses to finalize before the final whistle, removes the completed session from the registry, consumes the same session through `into_result()`, and serializes the canonical `MATCH_DATA_OK` result fields required by `PlayerCareerStats`: score, duration, player metadata, player match lines, and substitutions.
- Added fixture-scoped GDScript adapter methods to `FixtureMatchRunner`: `begin_live_fixture`, `advance_live_fixture`, `get_live_fixture_snapshot`, and `finish_live_fixture`.
- The adapter begins only the selected fixture; it does not run the rest of the round. On finalization it records the fixture in `PlayerCareerStats` first, then marks only that fixture completed in `SeasonSchedule`.
- Failed or premature native calls are rejected; the match-start UI remains locked until the live renderer and user-action interface are connected.

**Verification status:** source changes are committed but not yet locally compile-verified. Run `tools/verify_live_match_runtime.bat` after pulling. This remains compile-only and does not execute a match. No match simulation was executed for this step.

**Still incomplete:** event-delta generation, user-controlled-player identity/lineup-slot binding, pitch/player/ball live renderer, legal-window action selection, and end-to-end Godot scene wiring. Do not unlock kickoff until these are implemented and verified.


### Verification and adapter hardening (2026-12-21)

**Step 5a compile check:** the user ran `tools/verify_live_match_runtime.bat` after the native finalization implementation. Both `CORE_CARGO_CHECK` and `NATIVE_CARGO_CHECK` passed, ending with `LIVE_MATCH_RUNTIME_COMPILE_CHECK_OK`. The only compiler output was two dead-code warnings for demo-only helpers. This was compile-only; no match was simulated.

**Follow-up source hardening:**
- Live kickoff now rejects fixtures already marked completed and fixtures with an existing saved player record.
- Final result commit now has a recovery path for the narrow case where PlayerCareerStats was persisted but SeasonSchedule completion was interrupted. It reconciles the schedule from the existing record rather than consuming/simulating another match.
- Godot smoke verification now loads the live fixture runner and player career stats scripts, checks all four live adapter methods, validates result-persistence wiring and commit ordering.

**Important player identity finding:** the career-created player is stored separately in `CareerProfile`; `build_kleague_squad_with_states` currently constructs match squads only from real players in `runtime_players.json`. The career player therefore does not yet have a native Open Football player ID or guaranteed formation slot. The match-start preview marker is not proof of selection or participation. This must be solved before the user-controlled player can appear on the live pitch or receive match actions/stats.

**Next implementation priority:** define a persistent, collision-safe native ID for the career player; construct the player's initial Open Football skills from the approved position-average/age-adjustment policy without altering frozen source DB attributes; inject the player into their club's matchday candidate pool; then make lineup-slot selection explicit and verifiable. Keep kickoff locked until the selected XI snapshot confirms the career player's ID and slot. No match simulation was executed during these changes.
