# FC_Sim integration plan

FC_Sim uses an in-process Rust GDExtension. Godot owns presentation and input; the pinned Open Football `core` crate remains authoritative for match simulation. The target runtime does not require a separately launched HTTP server.

Pinned upstream source: `3e0766d26cab3bf959e1e5d5b5c2307ba545ed14`.
Preserve its Apache-2.0 license and notices.

## Implemented baseline

- Native Rust GDExtension links Open Football core.
- Runtime K League data includes 29 clubs and 698 players.
- The adapter maps selected club rosters into Open Football player and squad types.
- The adapter calls `FootballEngine::play_with_config()` for complete matches.
- Match results, events, player metadata/state, and sampled positions can be exported for Godot file-backed playback.
- The 698-player attribute mapping audit is recorded as 34,202 fields checked with zero mismatches; 10 Rust tests passed.

See [NATIVE_INTEGRATION.md](NATIVE_INTEGRATION.md), [KLEAGUE_PLAYER_DATABASE_INTEGRATION.md](KLEAGUE_PLAYER_DATABASE_INTEGRATION.md), and [ATTACK_INTEGRATION_AUDIT.md](ATTACK_INTEGRATION_AUDIT.md).

## Current formation/tactics integration gate

The runtime player DB contains detailed FM role eligibility for all 698 players, but the 29 club records do not yet contain verified club formations or tactical instructions. All club `team_type` values are currently `BALANCED` with `WAITING_FOR_PLAYER_ATTRIBUTES` status; these are not tactical source data.

The current native adapter therefore uses a fixed 4-4-2 and broad GK/DF/MF/FW selection. Do not label this as each club's actual formation.

See [K League formation and tactics data audit](FORMATION_TACTICS_DATA_AUDIT.md) for the field inventory, role coverage, Open Football formation contract, and acceptance criteria.

## Remaining integration gates

1. Acquire and verify each club's formation/tactical source data with season and source metadata.
2. Map FM detailed role eligibility to Open Football slots and select players by role fit rather than broad group/CA alone.
3. Pass verified club formation through `MatchSquad.tactics`; keep Open Football tactical decisions authoritative.
4. Add a 29-club local squad audit for role eligibility, duplicate IDs, XI completeness, and explicit fallbacks.
5. Validate full-match behavior across multiple clubs, seeds, and match conditions.
6. Add persistent native match-session operations for incremental advance/query if live simulation control is required.
7. Define authoritative integration for substitutions, injuries, condition, development, and career persistence without duplicating Open Football rules.
8. Expand Godot presentation and playback while keeping simulation decisions in Open Football core.
9. Retire remaining obsolete HTTP bridge code only after checking that no supported workflow still depends on it.
