# FC_Sim

FC_Sim is a Godot 4.7.1 game client integrating the Open Football Rust simulation core in-process through GDExtension. The target runtime does not require a separately launched HTTP server.

## Project structure

- `project.godot` — Godot project configuration.
- `scenes/` and `scripts/` — editable Godot UI, match-data extraction, and playback.
- `native/` — Rust GDExtension adapter and standalone diagnostic runner.
- `data/k_league_2027/` — runtime K League 2027 club and player data.
- `fc_sim_native.gdextension` — native library manifest.
- `vendor/open-football` — pinned upstream Open Football source.
- `docs/` — architecture, data integration, and validation notes.

## Requirements

- Windows 10 or later
- Godot 4.7.1 (project compatibility is declared as 4.7)
- Git
- Rust stable toolchain with Cargo

## First setup

Clone with submodules:

```bat
git clone --recurse-submodules https://github.com/nexthsy100/FC_Sim.git
cd FC_Sim
```

For an existing clone:

```bat
git submodule update --init --recursive
native\build_windows.bat
```

Then open the project in Godot. The native extension is loaded by the Godot client; no server process is started.

## Current implementation status

- **Open Football match execution:** the Rust adapter calls the upstream `FootballEngine::play_with_config()`; match rules and player decision logic remain in Open Football core.
- **K League data bridge:** the current runtime JSON snapshot contains 29 clubs (K1 14, K2 15) and 715 player records. The native adapter builds Open Football squads from selected clubs and maps source attributes into Open Football player skills.
- **Attribute provenance:** 322 players (45.0%) have attributes marked as read from an opened profile; 371 (51.9%) are marked as position-average estimates; 22 (3.1%) use position-group mean estimates. Presence and numeric range of an attribute do not establish that it is an individually verified player value.
- **Match-data export:** the adapter can return match result/statistics, events, player-state records, player metadata, and sampled player/ball positions. Position samples are exported at 250 in-match millisecond intervals.
- **Godot playback:** the client saves the returned match data to `user://match_data_latest.json` and provides a separate pitch playback view.
- **Tactical limitation:** the current K League squad adapter assigns a fixed 4-4-2 template to both teams. It does not yet import each club's actual formation or tactical instructions.
- **Session/API limitation:** matches are currently run as a complete synchronous engine call. A persistent native match-session API for incremental advance/query, live snapshots, and full career/world lifecycle is not implemented.

## Validation evidence

Older checked-in player-mapping and Godot loading logs refer to a 698-player database snapshot and must be treated as historical evidence, not as validation of the current 715-player snapshot. Current source contains a Rust assertion for 715 runtime players and the attribute-provenance audit is being added. A Godot diagnostic log records GDExtension registration; that alone does not establish full gameplay, tactical parity, or release readiness. See [K League player database integration](docs/KLEAGUE_PLAYER_DATABASE_INTEGRATION.md), [native integration](docs/NATIVE_INTEGRATION.md), and [attack integration audit](docs/ATTACK_INTEGRATION_AUDIT.md).

## Versioning

- FC_Sim project version: see [`VERSION`](VERSION).
- Component versions, pinned upstream revision, and data baseline: see [version policy](docs/VERSION.md).
- Release history: see [`CHANGELOG.md`](CHANGELOG.md).

## Upstream source and license

Open Football is pinned as a Git submodule at
`3e0766d26cab3bf959e1e5d5b5c2307ba545ed14`.
Its Apache-2.0 license and copyright notices must be preserved.
