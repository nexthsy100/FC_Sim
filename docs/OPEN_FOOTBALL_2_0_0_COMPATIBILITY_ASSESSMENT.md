# Open Football 2.0.0 Compatibility Assessment

## Scope

- FC_Sim repository: `nexthsy100/FC_Sim`
- Working branch: `upgrade/open-football-2.0.0`
- Baseline branch: `balance/match-balance`
- Baseline FC_Sim commit: `693cfd5e78dab3315c0d4f8bb8b2a3afd0ac85a4`
- Current Open Football source: tag `v2.0.0`, commit `389bcd5f7ea7a4d2c4d3b61d21c782a4132caffe`
- Previous Open Football source: tag `v1.9.330`, commit `d758679d2ab8aa1a0b7a9a57c6d37603f0423e9b`

No Open Football source has been replaced yet. This document records the compatibility findings before implementation.

## Upstream version difference

The upstream comparison from `v1.9.330` to `v2.0.0` reports:

- 31 commits ahead.
- 300 changed files across the full Open Football repository.
- 44 changed paths in `src/core/src/match/`, including match calibration and engine code.
- The workspace version changes from `1.9.330` to `2.0.0`.
- Rust edition remains `2024`.

The change is not just a version-number bump. The match engine has substantial changes in ball contests and flight, interception and possession, event dispatch, player positioning and steering, defender/midfielder/forward state handling, goalkeeper movement, and team-play decisions.

## FC_Sim-specific code that must be preserved

FC_Sim's `vendor/open-football` source is a checked-in source tree used by `native/Cargo.toml` through the path dependency `../vendor/open-football/src/core`. It is not safe to replace it wholesale.

The current FC_Sim source contains APIs and implementation changes that are not present in upstream `v2.0.0`:

1. **Resumable live-match lifecycle**
   - FC_Sim's `src/core/src/match/engine/engine/run/lifecycle.rs` is 1,512 lines.
   - Upstream `v1.9.330` and `v2.0.0` lifecycle source is 926 lines and does not provide `LiveMatchSession` or `PeriodRunner`.
   - FC_Sim uses this resumable lifecycle so Godot can advance a live match in bounded steps and retrieve snapshots.

2. **Live-match public API**
   - FC_Sim exports `LiveMatchSession`, `LiveMatchSnapshot`, `LivePlayerActionError`, and `LivePlayerSnapshot` from its match engine modules.
   - Upstream `v2.0.0` does not contain these types.
   - FC_Sim's `native/src/lib.rs` directly constructs and advances `LiveMatchSession`, and serializes `LiveMatchSnapshot`.

3. **User-controlled player actions**
   - FC_Sim adds `UserActionCommand` to the player state layer and stores a pending action on `MatchPlayer`.
   - The native integration uses Pass, Shoot, and Dribble commands.
   - Upstream `v2.0.0` does not contain `UserActionCommand` or `pending_user_action`.

4. **Diagnostics and movement instrumentation**
   - FC_Sim has additional state-cycle, Passing/Running transition, keeper-shot, motion-trace, and light-tick instrumentation in files including `player/state.rs`, `player/player.rs`, and `engine/tick/driver.rs`.
   - These files also changed upstream between `v1.9.330` and `v2.0.0`, so the FC_Sim changes must be merged into the new implementation rather than copied over blindly.

5. **Match clock configuration**
   - FC_Sim's clock source explicitly uses 45 simulated minutes per half in both Debug and Release builds.
   - Upstream `v2.0.0` uses 5 minutes per half in Debug and 45 minutes in Release.
   - Preserve FC_Sim's current clock contract unless a separate, tested product decision changes it.

6. **Match module exports**
   - FC_Sim adds the live-match types and user-action integration to its public module exports.
   - These exports are required by the native GDExtension and must be restored when porting.

A direct replacement of `vendor/open-football` with upstream `v2.0.0` would therefore break the native integration at compile time and remove required live-match behavior.

## Upstream match-engine changes requiring regression review

The upstream `Match improvements` change modifies many match-engine files, including:

- Ball interception, ownership, pass blocking, possession, saves, and ball flight.
- Player movement, positioning grids, steering, and state processing.
- Defender, midfielder, forward, and goalkeeper decision paths.
- Goalkeeper motion and save/interception behavior.
- Event dispatch and match highlights.
- New and expanded tests for timing, keeper reads, defender reads, midfielder reads, landing prediction, sprint ramping, and team stance.

These changes may improve behavior, but they can also change FC_Sim's current shot volume, pass/interception rates, player movement, restart timing, and keeper behavior. Those outcomes must be tested after the custom code is ported.

## Upstream calibration evidence

The new upstream `src/core/src/match/calibration.md` documents a 200-match seeded sample:

- Goals: 2.710 per match.
- Expected goals: 2.854 per match.
- Shots: 25.925 per match.
- Pass attempts: approximately 850.317 per team per match.
- Interceptions: approximately 27.047 per team per match.

The same document identifies high pass volume, frequent interceptions, too few corners and throw-ins, long live-play time, and frequent outfield state switching as remaining discrepancies in that upstream sample. The document also cautions that event definitions differ from external data providers. These figures are upstream reference evidence, not predictions for FC_Sim's compressed match runtime.

## Compatibility decision

**Status: direct update is not safe. A controlled port is required.**

The public Open Football core surface inspected so far is broadly recognizable, but FC_Sim depends on custom APIs that upstream does not provide. Several FC_Sim patches also overlap files changed by upstream.

Recommended implementation order:

1. Keep the current `balance/match-balance` branch untouched.
2. Port upstream `v2.0.0` match-engine changes into the new upgrade branch.
3. Reapply FC_Sim live-match lifecycle, user-action, clock, and diagnostic changes on top of the new engine.
4. Resolve compile/API conflicts without removing FC_Sim behavior.
5. Run focused Rust tests and the native release build locally.
6. Run Godot 4.7.2 native runtime and project smoke checks.
7. Only after these pass, run targeted match regression checks. Do not run a full match batch unless explicitly requested.

## Verification not yet performed

- No local Rust build has been run.
- No Godot 4.7.2 runtime test has been run.
- No full match simulation has been run.
- No source replacement or merge to `main` has been performed.
