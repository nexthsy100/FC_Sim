# FC_Sim Live Match Runtime Contract

## Goal
Run one selected fixture as an incremental Open Football session. Godot renders the current authoritative engine state while the engine advances. Do not finish a match first and present its recordings as live play.

## Current verified engine boundary
- Godot currently calls OpenFootballRuntime.simulate_fixture_match_data(...).
- Native code calls FootballEngine::<840, 545>::play_with_config(...).
- play_with_config owns the complete match lifecycle and returns only after all match states finish.
- The core lifecycle creates MatchField, MatchContext, StateManager, and position recording inside the full-match call. The per-tick loop is not currently exposed as a persistent external session.
- The match-start screen previously called FixtureMatchRunner.play_matchday, which ran every fixture in the selected competition round. That is not an acceptable live-match entry point.

## Required native API
1. begin_live_fixture(fixture_id, match_date, home_club_id, away_club_id, player_states_json) -> JSON
   - Validate fixture and squads, prepare engine state once, initialize kickoff, return the first authoritative snapshot and session ID.
2. advance_live_fixture(session_id, tick_budget) -> JSON
   - Advance a bounded number of engine ticks, not a complete match. Return a snapshot after the budget or at a stoppage/decision boundary.
3. get_live_fixture_snapshot(session_id) -> JSON
   - Return match clock, period, score, ball position/owner, active player positions/states, and newly emitted events.
4. finish_live_fixture(session_id) -> JSON
   - Allowed only after the final whistle. Build and return the same canonical match result shape consumed by PlayerCareerStats and SeasonSchedule.

## Required snapshot contract
- session_id, status (LIVE_MATCH_READY, LIVE_MATCH_TICK, LIVE_MATCH_FINISHED, or explicit failure)
- match_clock_ms, period, home_score, away_score
- field_width, field_height
- ball: {x, y, z, owner_id}
- players: [{player_id, team_id, x, y, facing, state, on_pitch}]
- events: [{event_id, type, match_clock_ms, team_id, player_id, payload}]
- is_finished
- Coordinates must come from the live MatchField; Godot may scale/flip coordinates for presentation but must not invent player trajectories or outcomes.

## Session architecture work still required
- Refactor/extract the private lifecycle state into an owned session object that preserves MatchField, MatchContext, StateManager, match-position recording, and current period state between calls.
- A bounded tick-step method must reuse the existing internal tick driver and all normal match lifecycle hooks (coach evaluation, tactical refresh, medical pass, substitution review, dead-time/goal sequences, period transitions, penalty shootouts).
- Keep full-match play_with_config as a compatibility wrapper that drives the same session to completion. Avoid maintaining two divergent match engines.
- Ensure Rust session storage is safe for Godot main-thread access and rejects unknown/finished session IDs.
- Add action-input hooks only after the live session is stable; user actions must be validated against the controlled player's current state and legal action window.

## UI behavior until native support exists
- The match-start screen remains locked and explains that the current native API only returns a completed match.
- It must never fall back to simulate_fixture_match_data or play_matchday.
- No real match simulation is executed by verification.
