# 2027 K League Player Database Integration

## Runtime data

FC_Sim includes the runtime player and club documents:

- `data/k_league_2027/runtime_players.json`
- `data/k_league_2027/runtime_teams.json`

The current checked-in player snapshot contains:

- 715 players with unique player IDs
- 29 clubs (14 K1, 15 K2)
- 322 players marked `PROFILE_OPENED_ATTRIBUTES_READ`
- 371 players marked `ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES`
- 22 players marked `ESTIMATED_FROM_POSITION_GROUP_MEAN`

The 393 estimated records (54.96%) must not be described as individually verified attributes. A profile URL or squad-list mention does not prove that the three shooting-range attributes were read from that player's profile. The provenance field `attribute_verification_status` is the classification used by the current audit.

Older validation logs in the repository refer to a 698-player snapshot. They are historical and do not validate the current 715-player snapshot.

The source records retain player identity, club, shirt number, age, height, nationality, CA/PA, source metadata, and the original stats. Schema 1.1 also retains the canonical `source_attributes` groups.

## Native match adapter

`native/src/lib.rs` embeds both runtime JSON documents at compile time and builds selected club rosters using Open Football's existing `PlayerBuilder`, `PlayerSkills`, `PlayerAttributes`, `MatchPlayer`, and `MatchSquad` types.

The selected squads are passed to Open Football's normal `FootballEngine::play_with_config()` execution path. FC_Sim does not reimplement the match engine or attack decision system.

Current adapter constraints:

- The default fixture is Suwon Samsung Bluewings (`SUWON_BLUEWINGS`) vs FC Seoul (`FC_SEOUL`), dated 2027-03-01.
- The current formation template is 4-4-2 for both teams.
- The adapter selects players by broad GK/DF/MF/FW source groups and assigns detailed tactical slots from that fixed template.
- Club-specific formation, tactical instructions, and detailed role mapping are not yet imported from the club database.
- The match-data path exports player metadata, events, state records, score/statistics, and player/ball positions sampled every 250 in-match milliseconds for Godot playback.

## Attribute conversion

FM Blog attributes use a 1-99 scale. Open Football skills use 1-20, so the numeric conversion is:

`1 + (FM attribute - 1) * 19 / 98`

The canonical source groups are technical (14), mental (14), physical (8), and goalkeeper (11 for goalkeeper records). Direct equivalents are mapped where available. Where Open Football has no direct FM source field, the adapter uses an explicitly documented nearest-source approximation; for example, technical first touch is derived from the corresponding technical source, while some goalkeeper distribution fields use technical passing/first-touch values.

Open Football current/potential ability uses a 1-200 scale. FM CA/PA (1-99) are retained in the data and mapped separately; their semantic equivalence and competitive calibration are not yet validated. Do not interpret a simple scale conversion as proof of CA/PA parity.

## Shooting-range input provenance

The native adapter maps `source_attributes.technical.long_shots`, `source_attributes.technical.technique`, and `source_attributes.physical.strength` into Open Football skills. It does not currently branch on `attribute_verification_status`; estimated values therefore enter the engine through the same mapping path as profile-read values.

The Open Football striking-range formula uses effective `long_shots` and `technique`, plus the direct mapped `strength` value. The baseline range audit is descriptive and does not reproduce match-time effective-skill modifiers. Do not change the source formula or tune shot thresholds until the estimated-versus-profile-read input effect is separated from other shot-decision factors.

## Verification evidence

Older `Log/player_mapping_cargo_diagnostic.txt` and `Log/db_load_validation.txt` artifacts record:

- 698 player records audited
- 49 fields checked per player (34,202 total)
- zero mismatches
- 10 Rust unit tests passed, zero failed
- 29 clubs and 698 players loaded in the historical Godot diagnostic

Those results verify the historical 698-player snapshot only. The Rust source now contains a 715-player count assertion, but current provenance and runtime loading evidence must be generated and inspected separately.

## Canonical data policy

- `runtime_players.json` schema 1.1 is the canonical runtime player database.
- `source_attributes` is the authoritative FM source-attribute record.
- `attribute_verification_status` describes the provenance confidence of those values; it is not currently enforced by the native builder.
- The original `stats` object remains temporarily for compatibility; it is not a competing canonical source.
- Open Football player/match objects are derived from the canonical database at runtime rather than stored as a second player database.
- Previous runtime player/team files are retained under `data/k_league_2027/backups/` with the `pre_native_mapping_20261216` suffix.

## Pending work

1. Audit and improve the 393 estimated player records, starting with the 3 shot-range attributes and then the full attribute set.
2. Validate CA/PA meaning and calibration against Open Football's ability model.
3. Replace fixed 4-4-2 slots with club-specific formations and detailed roles.
4. Validate full match behavior across multiple clubs and seeds.
5. Define how FC_Sim condition, injury, development, and career persistence interact with the Open Football player/match lifecycle.

## Age-adjusted average-estimated attributes (2026-12-17)

The editable master CSV now contains age-adjusted attribute values for exactly the 344 players listed in `fm27_korea_league_estimated_players.csv`. The 322 profile-read players are not age-adjusted by this pass. CA/PA and identity/roster fields are unchanged.

The CSV converter must preserve these explicitly adjusted values. For estimated profiles it loads populated attribute cells from the master CSV and only falls back to verified positional means for genuinely blank cells; it must not recalculate and overwrite populated age-adjusted values.

Regenerate the nested staging and runtime documents after pulling the update:

```powershell
python tools/convert_fm27_kleague_csv.py
python tools/build_fm27_runtime_database.py
python tools/audit_kleague_age_adjustments.py
```

The age-adjustment audit is separate from the general runtime database audit. It checks that the 344-player target list matches the master CSV and that each recorded changed value matches its original value plus its delta. Game/runtime behavior still requires a Godot-side load and match verification.
