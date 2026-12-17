# FC_Sim / Open Football architecture boundary

## Decision

- **Open Football is authoritative for match simulation.** Use its native player skill model, player builders, tactics, match flow, movement, passing, shooting, defending, goalkeeper, referee, and match-result logic wherever available.
- **FC_Sim is authoritative for the football management game outside the match engine.** FC_Sim owns the canonical player/club database, league and season structure, fixtures, registrations, contracts, transfers, injuries, training, development, morale/condition, saves, career progression, UI, and competition records.
- The Rust GDExtension is an adapter between FC_Sim data and Open Football. It must not become a second management database or reimplement match rules.
- Preserve source data. Mapping into Open Football must not destructively replace or discard FC_Sim's original player attributes, IDs, provenance, or verification metadata.

## Player data contract

1. FC_Sim keeps its canonical player record and stable string player ID.
2. The record retains the complete source attribute groups (technical, mental, physical, goalkeeping), source scale, provenance, and verification status.
3. The adapter maps those source attributes into Open Football's native `PlayerSkills` fields (technical, mental, physical, goalkeeping) on the engine's 1-20 scale. Direct semantic equivalents take priority.
4. Where no direct source equivalent exists, use an explicit, documented position-aware derivation or a neutral/default policy. Do not silently substitute unrelated values (for example, crossing for corners, finishing for penalties, or handling for every goalkeeper attribute).
5. Keep engine-specific mapped skills as a derived match payload, not as the canonical FC_Sim player record.
6. Map CA/PA only if their semantics and scale are confirmed compatible with Open Football's 1-200 ability fields. Do not assume a linear scale conversion is automatically equivalent to Open Football's own ability calibration.
7. Preserve stable FC_Sim IDs and maintain a separate deterministic Open Football numeric ID where the engine requires one.

## Match lifecycle and development

- Before a match, FC_Sim resolves the selected squad, lineup, tactical instructions, player availability, suspensions, injuries, condition, and current developed attributes.
- The adapter creates Open Football match players and supplies the current FC_Sim-derived skills and state.
- Open Football runs the match and returns the authoritative match result and available player/event statistics.
- FC_Sim persists the result and updates competition tables, player records, suspensions, injuries, fatigue, and career state.
- Training and development are FC_Sim systems. They update FC_Sim's canonical attributes and save data. The next match receives the updated values through the adapter.
- Open Football's own development APIs may be reused only if they fit this boundary and can be driven/persisted by FC_Sim; do not create competing sources of truth.

## Current audit findings (source inspection, not runtime verification)

- The source staging database has 698 players and 47 FM-style attributes across technical (14), mental (14), physical (8), and goalkeeper (11) groups.
- `tools/build_fm27_runtime_database.py::runtime_stats` currently collapses the source into 23 generic runtime stats.
- `native/src/lib.rs::build_fm_skills` then fills Open Football skill fields using several unrelated fallbacks. Examples include corners from crossing, free kicks from shooting, heading from a generic physical value, aggression from work rate, goalkeeper aerial reach from a generic goalkeeper average, and multiple goalkeeper fields from handling.
- Open Football's native `PlayerSkills` already defines detailed technical, mental, physical, and goalkeeper fields. Its skill model should be the target of the adapter rather than further shrinking the source into generic stats.
- The current match adapter constructs `Player` through `PlayerBuilder`, then wraps it with `MatchPlayer::from_player`.
- The current adapter sets condition and fitness to fixed values (9000) and does not read a persisted FC_Sim training/development state.
- Current evidence does not establish that training growth is saved or passed into the next match. That lifecycle remains to be implemented and runtime-tested.

## Runtime database migration status

- The canonical player runtime database now uses schema version 1.1 and preserves the complete source groups: technical (14), mental (14), physical (8), and goalkeeper (11 for goalkeepers).
- The previous generic `stats` object remains temporarily for compatibility with existing Godot consumers; the Rust match adapter prioritizes `source_attributes`.
- Open Football technical, mental, and physical fields are mapped from their direct semantic source fields. Goalkeeper fields use the 11 direct goalkeeper attributes; goalkeeper first touch and passing use the corresponding technical attributes. Non-goalkeepers do not receive synthetic goalkeeper source values.
- The previous runtime player and team databases are preserved under `data/k_league_2027/backups/*_pre_native_mapping_20261216.json`. The generator also creates these backups before replacing runtime outputs when they do not already exist.
- The Godot database loader validates the 14/14/8 source groups and the 11 goalkeeper fields for goalkeeper records.
- Rust adapter now validates all required source keys and 1..99 numeric ranges before mapping; missing, non-numeric, out-of-range, and non-goalkeeper goalkeeper data fail explicitly instead of silently becoming 50. Six Rust unit tests cover scale endpoints/midpoint and invalid source records.
- The Python audit now checks exact source-key sets and every source value range, not only group counts.
- GitHub data/code migration is committed, but local generator execution, Python audit, Rust compilation/tests, and Godot runtime loading have not yet been verified.

## Implementation sequence

1. Change the runtime data contract to retain all original attribute groups and metadata without lossy collapse.
2. Implement and unit-test a documented source-to-Open-Football mapping table. Prefer direct semantic mappings; explicitly flag approximations and defaults.
3. Add validation for missing/out-of-range attributes, goalkeeper completeness, position groups, and deterministic ID mapping.
4. Emit per-player mapping diagnostics and verify representative outfield and goalkeeper profiles.
5. Add a FC_Sim-owned player development/save model and feed its current values and condition into match creation.
6. Verify a controlled before/after training test: save a changed FC_Sim player, reload, create the next match, and prove the changed native skill values reach Open Football.
7. Verify match results/statistics return to FC_Sim and update career/competition records.

## Non-goals

- Do not reimplement Open Football's match simulation, player movement, tactical decision-making, referee logic, or match calculations in FC_Sim.
- Do not let Open Football become the owner of FC_Sim career saves, transfer/contract systems, league scheduling, or management UI.
- Do not alter Open Football's core calculations merely to compensate for bad input mapping. Fix the adapter/data contract first.
