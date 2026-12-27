# Native Rust integration (Open Football 2.0.0)

## Architecture

FC_Sim uses an in-process Rust GDExtension. Godot owns the UI, input, career persistence, and presentation. The pinned Open Football 2.0.0 `core` crate is the authoritative match engine. The upstream Axum `web` crate is not embedded; the runtime does not require a separately launched HTTP server.

The Native crate links `vendor/open-football/src/core` directly. The workspace version in `vendor/open-football/Cargo.toml` is `2.0.0`; the Native dependency is a path dependency to that core crate.

## Implemented match execution paths

### Live career fixture

The in-game match screen uses an incremental live-session path:

1. `match_start.gd` starts a prepared fixture through `FixtureMatchRunner.begin_live_fixture()`.
2. `FixtureMatchRunner` validates the fixture, career profile, prepared starting XI, and player-state payload, then calls Native `begin_live_fixture()`.
3. Native builds both squads and creates `LiveMatchSession<840, 545>` from Open Football Core.
4. Godot repeatedly calls `advance_live_fixture(session_id, tick_budget)`; Native advances the same session and returns authoritative snapshots for rendering.
5. At the final whistle, Godot calls `finish_live_fixture()`. Native converts the Open Football result into a compact match-data payload, and `FixtureMatchRunner` commits player statistics before marking the schedule fixture complete.

The Native session registry is thread-local and currently permits one active live fixture per runtime thread. It also exposes snapshot, cancel, halftime movement/restart, and live balance update operations.

### Completed fixture / batch path

The Native API also retains `simulate_fixture_match_data()`, `simulate_fixture_batch_match_data()`, and the K League/demo helpers. These use the completed-match `FootballEngine::play_with_config()` route for scheduled background/batch results and diagnostics. They are not the incremental live-screen session path.

## Implemented FC_Sim-to-Open Football bridges

- **Player identity and roster:** runtime K League player records are mapped into Open Football player, skill, attribute, and squad structures. FC_Sim career-player metadata can be injected into the candidate roster without mutating the frozen master database.
- **Starting XI:** Open Football's own squad selector chooses the XI. The career player's eligibility and position-group compatibility are validated; injured or banned career players are not force-selected.
- **Club formations:** the Native adapter reads each club's declared runtime formation/tactic and maps it to Open Football's formation slots. Missing or unsupported formations fail explicitly instead of silently falling back to a generic 4-4-2.
- **Match tactics:** the career team's selected mentality, build-up, pressing, defensive line, width, and tempo are attached by Godot and mapped into an Open Football `GamePlan`/coach card in Native. Other clubs retain their formation-derived tactical baseline.
- **Pre-match player state:** `PlayerCareerState` supplies condition, fitness, injury, and ban flags. Native maps these into Open Football player state and selection eligibility.
- **Live balance:** the seven FC_Sim match-balance values are applied through a scoped Native guard and read back from the engine settings.
- **Match result:** Native exports score, player match statistics, minutes, cards, substitutions, and selected physical/injury fields. `PlayerCareerStats` persists per-fixture player records and aggregates season/career totals. `SeasonSchedule` is marked complete only after the result is saved, with a recovery path for interrupted commits.

## Current integration gaps

The following are real remaining integration tasks; do not describe them as already complete:

1. **Post-match condition and fitness persistence:** pre-match condition/fitness are sent to Open Football, and the final result exports physical fields such as starting condition and final match energy. The current `PlayerCareerState` flow does not yet apply a verified post-match condition/fitness update from those outputs.
2. **Injury and suspension lifecycle:** the result can report whether an injury was recorded and exports cards, but FC_Sim does not yet have a complete authoritative workflow that turns those events into injury duration, recovery, ban duration, and future fixture eligibility.
3. **Training/development feedback:** match statistics are persisted, but training growth and player attribute development are not yet reconciled as a complete career progression loop with the Open Football player model.
4. **Tactical fidelity:** the current Godot tactical dials are translated into a limited set of Open Football coach-plan values. This is not a one-to-one import of every upstream tactical instruction or every player role instruction.
5. **Player attribute provenance:** the runtime database contains a mixture of profile-read attributes and estimated/position-group values. Those provenance classes must remain visible and should not be treated as equally verified.
6. **Full match validation:** builds and bounded runtime checks do not prove full-duration gameplay correctness. Multi-club, multi-seed full-duration tests and gameplay review remain separate gates.
7. **Upstream web workflows:** the full upstream web/database/WASM viewer feature set has not been ported into Godot; only the required Native Core integration is in scope.

## Validation evidence and limits

Relevant existing verification logs include:

- `Log/native_release_build.txt`: focused Core/Native tests, Native check, Release build, DLL copy, and SHA-256 equality.
- `Log/verify_native_dll_runtime_20261227_111328.txt`: Godot 4.7.2 loaded the GDExtension and emitted the Native load marker.
- `Log/live_native_api_verify_fresh.txt`: a live session was created, its 22-player initial snapshot and starting XI were confirmed, and it was cancelled with zero match ticks advanced.
- `Log/open_football_2_runtime_readiness.txt`: bounded Native/session, halftime, and match-screen readiness checks; no full match simulation was run.

These checks establish compilation, extension loading, and bounded live-session API readiness. They do not establish full-match balance, all restart scenarios, or post-match career progression.

Older `Log/player_mapping_cargo_diagnostic.txt` and `Log/db_load_validation.txt` refer to 698 players and are historical. Do not use them as validation for the current runtime data snapshot.

## Windows build

1. Install Git, Rust stable, and Cargo.
2. Run `tools\\build_native_release.bat` for focused tests plus the Native Release DLL build, or `native\\build_windows.bat` for the Native Release build.
3. Verify the generated `dll\\fc_sim_native.dll` and `dll\\fc_sim_native.gdextension`.
4. Run `tools\\verify_native_dll_runtime.bat` with Godot 4.7.2 to confirm extension loading.
5. Run bounded live-session verification before any explicitly requested full-match test.

## Next engineering gates

1. Implement and test post-match condition/fitness reconciliation from Open Football's physical result fields.
2. Define injury and card suspension duration/recovery rules and persist future eligibility in FC_Sim career state.
3. Connect training and attribute development to the career player model without duplicating match-engine rules.
4. Add focused integration tests for the above state transitions and interrupted result commits.
5. After those gates pass, perform controlled full-duration match validation across multiple clubs and seeds.
6. Preserve Open Football's Apache-2.0 license and notices, and the license obligations of godot-rust and all other dependencies when distributing the extension.
