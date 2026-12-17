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

## Remaining integration gates

1. Map each club's actual formation, tactical instructions, and detailed player roles; the current squad adapter uses a fixed 4-4-2 template.
2. Add persistent native match-session operations for incremental advance/query if live simulation control is required.
3. Validate full-match behavior across multiple clubs, seeds, and match conditions.
4. Define authoritative integration for substitutions, injuries, condition, development, and career persistence without duplicating Open Football rules.
5. Expand Godot presentation and playback while keeping simulation decisions in Open Football core.
6. Retire remaining obsolete HTTP bridge code only after checking that no supported workflow still depends on it.
