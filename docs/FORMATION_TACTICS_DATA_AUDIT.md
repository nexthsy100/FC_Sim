# K League formation and tactics data audit

## Scope

- Branch: `main`
- Input: `data/k_league_2027/runtime_teams.json`, `data/k_league_2027/runtime_players.json`
- Native consumer: `native/src/lib.rs::build_kleague_squad()`
- Upstream formation contract: pinned Open Football `MatchSquad.tactics: Tactics` and `MatchTacticType`

## Findings

### Club records do not yet contain formation or tactical instructions

The 29 runtime team records contain club identity, league, colors, source URLs, roster verification metadata, and `team_type`. They do not contain a formation field, tactical style, defensive line, pressing instruction, or other per-club match instructions.

All 29 records currently have:

- `team_type = BALANCED`
- `team_type_status = WAITING_FOR_PLAYER_ATTRIBUTES`

These values are placeholders/status metadata, not evidence that all clubs actually play the same balanced tactic. They must not be translated into a fabricated 4-4-2 or a guessed tactical profile.

### Player role eligibility is available

All 698 player records have a non-empty `fm_positions` array. The observed role codes are:

| FM role | Records containing role |
|---|---:|
| GK | 47 |
| DC | 137 |
| DL | 59 |
| DR | 62 |
| DM | 73 |
| MC | 119 |
| WBR | 25 |
| WBL | 29 |
| AMC | 83 |
| AMR | 91 |
| ST | 119 |
| AML | 94 |
| ML | 13 |
| MR | 9 |

A player can list multiple roles, so these counts are role memberships and must not be summed as unique players. The broad `position` group (GK/DF/MF/FW) is also present, but is too coarse to select a natural formation slot by itself.

`fm_positions` is a list of position eligibility codes. It is not a club formation, a starting-XI assignment, or a role-duty/instruction record.

## Current native behavior

`build_kleague_squad()` currently:

1. loads all players belonging to the selected club;
2. selects the highest-`fm_ca` available player from each broad group in a fixed 4-4-2 slot sequence;
3. assigns the corresponding Open Football `PlayerPositionType` to that slot;
4. assigns `Tactics::new(MatchTacticType::T442)` to every club.

This ignores the detailed `fm_positions` eligibility list when choosing the XI and slot positions. It also means the current 4-4-2 is an adapter default, not verified club tactical data.

## Open Football contract

The pinned Open Football core supports these `MatchTacticType` values:

- 4-4-2
- 4-3-3
- 4-5-1
- 4-2-3-1
- 3-5-2
- 4-4-2 Diamond
- 4-4-2 Diamond Wide
- 4-4-2 Narrow
- 4-1-4-1
- 4-4-1-1
- 3-4-3
- 1-3-3-3
- 4-3-1-2
- 4-2-2-2

The native `MatchSquad` already accepts a `Tactics` value. Therefore, the primary integration gap is not a missing Open Football formation engine; it is the absence of verified club formation/tactical source data and the current coarse FC_Sim squad-selection adapter.

## Safe implementation sequence

1. **Do not guess formations.** Add a versioned per-club tactical source only after each value has a source, season, and verification status.
2. **Build a role-eligibility adapter.** Map FM position codes to Open Football `PlayerPositionType` slots and use `fm_positions` to rank eligible players. Keep broad GK/DF/MF/FW as a fallback only when no detailed position is available.
3. **Validate formation coverage.** For every club and supported formation, report whether an XI can be filled without assigning a player to an ineligible slot. Record any emergency fallback explicitly.
4. **Pass verified club tactics through `MatchSquad.tactics`.** Preserve Open Football's existing tactical and match decision logic; do not recreate it in FC_Sim.
5. **Run the 29-club squad audit locally.** Require 29/29 clubs to produce an XI, no duplicate player IDs within a team, no invalid role assignments, and a traceable formation/source record.
6. **Run match simulations only after the squad audit passes.** Formation selection and player-slot mapping must be verified before interpreting match balance results.

## Acceptance criteria

- Each club has a sourced formation value and source metadata, or an explicit `UNVERIFIED` state.
- Every selected starter is eligible for the assigned detailed role according to `fm_positions`, unless an explicitly logged emergency fallback is used.
- The native log prints club ID, selected formation, source/verification status, each starter's FM role eligibility, assigned Open Football slot, and selection reason.
- No club is silently assigned a supposedly real formation based only on `BALANCED` or a broad player group.
- Existing Open Football attack, defence, and tactical logic remains authoritative.

## Local role-eligibility audit runner

A read-only PowerShell audit runner is available at `native/run_kleague_role_eligibility_audit.ps1`. It reads the committed 29-club / 698-player runtime JSON and writes timestamped detail CSV, club summary CSV, and TXT log files under `Log/`.

Run from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\native\run_kleague_role_eligibility_audit.ps1
```

The runner evaluates the current 4-4-2 adapter shape only. It ranks preferred FM roles above related roles and broad GK/DF/MF/FW fallbacks, records the selected player's FM roles and fit class for every slot, and rejects duplicate player assignments. It deliberately does not edit the database, select a real-world club formation, or call the match engine.

Interpretation:
- `PREFERRED_ROLE`: the player's FM role list directly contains a role accepted for that slot.
- `RELATED_ROLE`: the player's FM role list contains a documented adjacent role accepted by this audit's mapping.
- `GROUP_FALLBACK`: only the broad GK/DF/MF/FW group supports the assignment; this is not detailed-role eligibility.
- `MISSING`: no unselected player remains even at broad-group fallback.

This is a pre-integration data audit, not a runtime match test. Its compatibility map is a proposal that must be reviewed before the same rules are moved into the Rust adapter.
