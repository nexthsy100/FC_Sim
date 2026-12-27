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
- **Competition-specific discipline:** each fixture payload carries its competition family (`domestic` or `continental`). Native sets `Player::on_next_fixture_family()` before squad selection, so Open Football's eligibility selector sees the matching suspension. After the result, Native serves one existing suspension match only for a player who did not appear, then applies that match's yellow/red-card result through `Player::on_match_disciplinary_result()`. New cards are applied after suspension serving, so a red card cannot be served on the fixture that caused it. The complete `PlayerAttributes` serialization carries both disciplinary books and their yellow-card tallies across saves. Friendlies neither add nor serve competitive suspensions.
Legacy generic `is_banned` saves without a serialized discipline ledger migrate to one domestic suspension instead of being silently unbanned.
- **Physical-state persistence:** Native exports the resulting full `PlayerAttributes` plus the complete public `PlayerLoad` fields for the fixture's registered rosters. `PlayerCareerStats` stores this physical-state delta inside the durable fixture record. `PlayerCareerState` applies it once using a fixture-ID ledger stored alongside the player state, so a saved result can safely replay an interrupted state/schedule commit without applying fatigue or injury twice.
- **Date simulation ordering:** `simulate_until_date()` now processes one fixture at a time in date/fixture-ID order. It builds a fresh Native payload for each fixture and commits that fixture's physical state before simulating the next one. The shared-state Native batch endpoint remains available for diagnostics/legacy callers, but the career date-advance path deliberately does not use it.
- **Live balance:** the seven FC_Sim match-balance values are applied through a scoped Native guard and read back from the engine settings.
- **Match result:** Native exports score, player match statistics, minutes, cards, substitutions, and post-match physical state. `PlayerCareerStats` persists per-fixture player records and aggregates season/career totals. `SeasonSchedule` is marked complete only after the result and physical state are saved, with a recovery path for interrupted commits.

## Current integration gaps

The following are real remaining integration tasks; do not describe them as already complete:

1. **Training/development feedback:** training sessions, weekly limits, fitness costs, dates, XP ledgers, and rollback are persisted and covered by a Godot integration test. However, earned XP is not yet converted into actual player attribute growth or passed through Open Football's `PlayerDevelopment` model. Do not present the XP ledger as completed attribute progression.
2. **Season rollover:** the Open Football discipline API exposes season reset/clear methods, but FC_Sim's season transition pipeline does not yet invoke them. Pending suspensions and accumulated yellows therefore need an explicit season-boundary policy before a new season is started.
3. **Tactical fidelity:** the current Godot tactical dials are translated into a limited set of Open Football coach-plan values. This is not a one-to-one import of every upstream tactical instruction or every player role instruction.
4. **Player attribute provenance:** the runtime database contains a mixture of profile-read attributes and estimated/position-group values. Those provenance classes must remain visible and should not be treated as equally verified.
5. **Full match validation:** builds and bounded runtime checks do not prove full-duration gameplay correctness. Multi-club, multi-seed full-duration tests and gameplay review remain separate gates.
6. **Upstream web workflows:** the full upstream web/database/WASM viewer feature set has not been ported into Godot; only the required Native Core integration is in scope.

## Career lifecycle bounded verification (rerun required after latest changes)

- `tools/verify_open_football_physical_state.bat` now runs the Native physical-state/recovery tests and the new discipline lifecycle tests before the Release build, Godot parse, physical-state persistence test, and DLL load check.
- `tools/verify_open_football_career_lifecycle.bat` is the grouped verification entry point. It runs the Native recovery and discipline suites, Release build, Godot 4.7.2 parse, training reward XP/fitness/date/weekly-limit/rollback test, fake-runtime fixture commit and retry-idempotency test, physical-state save/reload test, and DLL runtime load.
- Native tests cover full `PlayerLoad` restoration, official post-match exertion, multi-day condition/load recovery, exact injury-to-rehabilitation countdown progression, yellow accumulation, red-card suspension, suspension serving, competition-family separation, and serialized discipline persistence.
- These checks deliberately do not run a full match or advance live match ticks. They must be run on the user's Windows machine; a source commit is not a substitute for the resulting PASS log.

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

1. Run `tools/verify_open_football_career_lifecycle.bat` on Windows and resolve any compile, parse, persistence, or runtime-load failures.
2. Connect the existing training XP ledger to actual attribute progression through Open Football's `PlayerDevelopment` rules, preserving potential ceilings and age/plasticity constraints; do not invent an XP-to-attribute conversion.
3. Define and wire the season-boundary policy for yellow-card reset and active suspension carry-over.
4. Add an end-to-end career-date advance test covering multiple fixtures, recovery, discipline serving, and interruption/retry.
5. After those gates pass, perform controlled full-duration match validation across multiple clubs and seeds only when explicitly requested.
6. Preserve Open Football's Apache-2.0 license and notices, and the license obligations of godot-rust and all other dependencies when distributing the extension.
