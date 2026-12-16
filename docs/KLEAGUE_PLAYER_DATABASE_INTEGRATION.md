# 2027 K League Player Database Integration

## Source data

FC_Sim now vendors the runtime player and club documents from the main FC game database:

- `data/k_league_2027/runtime_players.json`
- `data/k_league_2027/runtime_teams.json`

Snapshot totals at integration time:

- 698 players
- 29 clubs (14 K1, 15 K2)
- 322 profiles with individually read FM27 attributes
- 376 profiles with attributes estimated from position averages
- 698 unique player IDs

The source records retain `fm_verification_status`, `fm_profile_url`, `data_source`, club ID, shirt number, age, height, nationality, CA/PA and the original `stats` dictionary.

## Native match adapter

`native/src/lib.rs` reads both JSON files at compile time and maps a selected club roster into Open Football's existing `PlayerBuilder`, `PlayerSkills`, `PlayerAttributes`, `MatchPlayer` and `MatchSquad` types.

The normal match engine remains unchanged: `FootballEngine::play_with_config()` still executes the full Open Football match and attack logic.

The initial default fixture is:

- Home: Suwon Samsung Bluewings (`SUWON_BLUEWINGS`)
- Away: FC Seoul (`FC_SEOUL`)
- Match date: 2027-03-01
- Formation: 4-4-2 for both teams (temporary adapter default)

The adapter selects the highest-FM-CA available players by broad position group for the starting XI (GK, 4 DF, 4 MF, 2 FW), then maps up to nine remaining players to the substitutes list. Specific left/right/centre tactical slots are currently assigned from the 4-4-2 template; the source DB's broad GK/DF/MF/FW category is not itself a detailed tactical-role system.

## Attribute conversion

FM Blog attributes use a 1-99 scale. Open Football skills use 1-20, so numeric conversion is:

`1 + (FM attribute - 1) * 19 / 98`

Open Football current/potential ability uses 1-200, but FM CA/PA (1-99) are **not yet converted into authoritative Open Football ability values**. Their semantic equivalence and calibration have not been validated, so the adapter must not treat a simple linear rescale as a verified mapping. CA/PA compatibility is a separate pending validation task.

The FM source has fewer attributes than Open Football's full skill model. Direct equivalents are used where available; missing Open Football attributes are populated from the nearest available FM attribute (for example, first touch/technique from ball control, off-the-ball from positioning, and natural fitness from stamina). This is an explicit approximation, not a claim that every Open Football skill has a direct FM27 source field.

## Diagnostics

The native log emits:

- `[FC_Sim][PlayerMap]`: each selected starter's club, name, ID, broad position, FM CA/PA and source verification status.
- `[FC_Sim][KLeagueRoster]`: team names, roster counts and mapped player IDs.
- Existing `[FC_Sim][AttackCensus]` diagnostics remain enabled.

## Verification status

The database documents were parsed and checked through the repository integration workflow: 698 player rows, 29 club rows, 698 unique player IDs, and the default Suwon/Seoul squads each have enough players in every required broad position group.

A local Rust build, Godot launch, and match-log run have **not** yet been executed in this environment. Run `cargo build --manifest-path native\\Cargo.toml`, copy the rebuilt DLL into `bin/windows/debug`, then launch FC_Sim and use the match/data buttons to validate the real-player match.


## Canonical source-attribute database migration (2026-12-16)

- `data/k_league_2027/runtime_players.json` is now schema 1.1 and is the canonical FC_Sim player runtime database.
- All 698 players retain the complete source attribute groups in `source_attributes`: technical 14, mental 14, physical 8, and goalkeeper 11 for goalkeeper records. The original `stats` object remains temporarily for compatibility only.
- The Rust adapter maps those source groups directly to Open Football `PlayerSkills`; the match payload is derived at runtime and is not stored as a competing canonical player record.
- Previous runtime player/team files are retained in `data/k_league_2027/backups/` with the `pre_native_mapping_20261216` suffix.
- The runtime data, generator, Rust adapter, Godot loader validation, and audit script have been updated on the integration branch. Local Python generation/audit, `cargo test`/build, and Godot runtime loading are still required before behavior is considered verified.
- CA/PA scale compatibility and persisted FC_Sim development/condition flow remain separate pending tasks.
