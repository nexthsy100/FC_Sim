# Native Rust integration (serverless direction)

## Architecture decision

FC_Sim uses an in-process Rust GDExtension. Godot owns the UI, input, and match-data playback; the pinned Open Football `core` crate remains authoritative for match simulation. The upstream Axum `web` crate is not embedded, so the target runtime does not require a separately launched HTTP server.

## Implemented native path

The Rust crate under `native/`:

- builds as both a GDExtension library and a Rust library used by the standalone diagnostic executable;
- links the pinned `vendor/open-football/src/core` crate directly;
- reads `data/k_league_2027/runtime_players.json` and `runtime_teams.json` at compile time;
- maps selected K League player records into Open Football player, skill, attribute, and squad structures;
- exposes Godot methods for a match summary, K League match-data simulation, and demo match-data simulation;
- runs the complete fixture through Open Football's `FootballEngine::play_with_config()`;
- exports score/statistics, events, player-state data, player metadata, and sampled player/ball positions for Godot playback.

The current runtime database snapshot has 715 players across 29 clubs (K1 14, K2 15). The current data contains 322 profile-read attribute records and 393 records whose attributes are position-average or position-group mean estimates. The native adapter does not yet treat those provenance classes differently.

The current default data fixture is Suwon Samsung Bluewings (`SUWON_BLUEWINGS`) against FC Seoul (`FC_SEOUL`), dated 2027-03-01. The K League squad adapter currently uses a fixed 4-4-2 template for both sides. A club-specific formation/tactics bridge is not yet implemented.

## What is not implemented

This is beyond a load-only scaffold, but it is not yet a complete career/world integration. In particular:

- there is no persistent native match-session object with incremental `create/load/advance/query` operations;
- Godot receives completed match data for file-backed playback, not a live stream of authoritative snapshots while the engine is running;
- actual club formations, tactical instructions, detailed positional roles, and substitutions/career state are not yet fully bridged from FC_Sim data;
- the full upstream web-layer feature set has not been replaced with native Godot workflows.

## Validation evidence and limits

Older `Log/player_mapping_cargo_diagnostic.txt` and `Log/db_load_validation.txt` logs refer to 698 players and must be treated as historical. They do not validate the current 715-player snapshot or its attribute provenance. The current Rust source asserts 715 player records; current Godot loading and full-match behavior still require separate runtime logs.

A successful Rust build alone does not validate Godot loading; a successful load alone does not validate match simulation or the exported playback data.

## Build on Windows

1. Install Git, Rust stable, and Cargo.
2. Initialize the upstream submodule: `git submodule update --init --recursive`.
3. Run `native\build_windows.bat`.
4. Open the project in the supported Godot version and verify that the extension loads.
5. Run the K League match-data path and inspect the generated log and `user://match_data_latest.json`.

## Next engineering gates

1. Improve the provenance and quality of estimated player attributes; do not treat estimated values as verified.
2. Import each club's actual formation and tactical instructions, mapping detailed player roles rather than relying on the fixed 4-4-2 adapter.
3. Validate match data and gameplay over multiple clubs, seeds, and full-duration fixtures.
4. Bridge authoritative substitutions, player condition/development, and career state without duplicating Open Football rules.
5. Expand editable Godot presentation while keeping match rules in Open Football core.

## Licensing

The pinned Open Football source is Apache-2.0; preserve its license and notices. Preserve the license obligations of godot-rust and all other dependencies when distributing the extension.
