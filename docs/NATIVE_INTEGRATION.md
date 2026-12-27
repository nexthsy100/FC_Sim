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
- **Pre-match player state:** `PlayerCareerState` supplies condition, fitness, injury/ban flags, the serialized Open Football `PlayerAttributes`, and all public `PlayerLoad` rolling-window fields. Native restores these before squad selection, ages workload windows to the fixture date, and advances persisted injury/recovery day counters before selection.
- **Daily career recovery:** when a player's saved `PlayerLoad.last_decay_day_ordinal` is available, Native replays each missed calendar day in order through Open Football's `Player::process_career_day_recovery()`. That public bridge runs the original condition/injury recovery, recovery-debt and jadedness logic, fitness atrophy, and match-readiness progression while aging `PlayerLoad`; the same date is idempotent. Legacy states without a recovery date only seed the load clock and do not receive invented historical recovery.
- **Official post-match physical processing:** after each completed fixture, Native retains a clone of the hydrated Open Football player objects and calls `Player::on_match_exertion()` with the engine's `PlayerMatchPhysicalSnapshot` values (minutes, starting condition, final match energy, high-intensity hint, and in-match injury grade). This reuses Open Football's condition-drop, load, jadedness, recovery-debt, sharpness, and post-match injury rules instead of duplicating those formulas in Godot.
- **Physical-state persistence:** Native exports the resulting full `PlayerAttributes` plus the complete public `PlayerLoad` fields for the fixture's registered rosters. `PlayerCareerStats` stores this physical-state delta inside the durable fixture record. `PlayerCareerState` applies it once using a fixture-ID ledger stored alongside the player state, so a saved result can safely replay an interrupted state/schedule commit without applying fatigue or injury twice.
- **Date simulation ordering:** `simulate_until_date()` now processes one fixture at a time in date/fixture-ID order. It builds a fresh Native payload for each fixture and commits that fixture's physical state before simulating the next one. The shared-state Native batch endpoint remains available for diagnostics/legacy callers, but the career date-advance path deliberately does not use it.
- **Live balance:** the seven FC_Sim match-balance values are applied through a scoped Native guard and read back from the engine settings.
- **Match result:** Native exports score, player match statistics, minutes, cards, substitutions, and post-match physical state. `PlayerCareerStats` persists per-fixture player records and aggregates season/career totals. `SeasonSchedule` is marked complete only after the result and physical state are saved, with a recovery path for interrupted commits.

## Current integration gaps

The following are real remaining integration tasks; do not describe them as already complete:

1. **Suspension lifecycle:** Open Football's injury state and recovery-day counters are now persisted and advanced before the next fixture. Card accumulation, suspension duration, and competition-specific ban clearing are not yet reconciled into FC_Sim's durable career state.
2. **Training/development feedback:** match statistics and physical state are persisted, but training growth and player attribute development are not yet reconciled as a complete career progression loop with the Open Football player model.
3. **Suspension lifecycle:** card accumulation, suspension duration, and competition-specific ban clearing are not yet reconciled into FC_Sim's durable career state.
4. **Tactical fidelity:** the current Godot tactical dials are translated into a limited set of Open Football coach-plan values. This is not a one-to-one import of every upstream tactical instruction or every player role instruction.
5. **Player attribute provenance:** the runtime database contains a mixture of profile-read attributes and estimated/position-group values. Those provenance classes must remain visible and should not be treated as equally verified.
6. **Full match validation:** builds and bounded runtime checks do not prove full-duration gameplay correctness. Multi-club, multi-seed full-duration tests and gameplay review remain separate gates.
7. **Upstream web workflows:** the full upstream web/database/WASM viewer feature set has not been ported into Godot; only the required Native Core integration is in scope.

## New physical-state verification (added; execution pending)

- `tools/verify_open_football_physical_state.bat` runs the Native physical-state unit tests, builds the Release DLL, performs a Godot 4.7.2 project parse, checks fixture-state idempotency/save-reload using an isolated safe-verification file, and verifies DLL loading.
- The Native unit tests cover restoration of every `PlayerLoad` field and the official `on_match_exertion()` result/export path.
- This workflow deliberately does not run a full match or advance live match ticks. Its PASS status must be established by running it on the user's Windows machine.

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

1. Run the new physical-state verification workflow and resolve any Native compile, Godot parse, or persistence failures.
2. Connect competition-specific card accumulation and suspension duration to future fixture eligibility.
3. Connect training and attribute development to the career player model without duplicating match-engine rules.
4. Add focused tests for condition/fitness recovery and interrupted commits across multiple fixtures.
5. After those gates pass, perform controlled full-duration match validation across multiple clubs and seeds only when explicitly requested.
6. Preserve Open Football's Apache-2.0 license and notices, and the license obligations of godot-rust and all other dependencies when distributing the extension.
