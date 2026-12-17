# 2027 K League Player Database Integration

## Runtime data

FC_Sim includes the runtime player and club documents:

- `data/k_league_2027/runtime_players.json`
- `data/k_league_2027/runtime_teams.json`

The checked-in snapshot contains:

- 698 players with unique player IDs
- 29 clubs (14 K1, 15 K2)
- 322 profiles with individually read FM27 attributes
- 376 profiles with attributes estimated from position averages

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

## Verification evidence

The checked-in `Log/player_mapping_cargo_diagnostic.txt` records:

- 698 player records audited
- 49 fields checked per player (34,202 total)
- 47 goalkeepers and 651 field players
- zero mismatches
- 10 Rust unit tests passed, zero failed

The checked-in `Log/db_load_validation.txt` records 29 clubs (K1 14, K2 15), 698 players loaded, and successful `OpenFootballRuntime` registration in Godot 4.7.2.

These results verify the recorded mapping and loading checks. They do not establish that every club's tactics are imported, that match outcomes are calibrated, or that all career/gameplay systems are integrated.

## Canonical data policy

- `runtime_players.json` schema 1.1 is the canonical runtime player database.
- `source_attributes` is the authoritative FM source-attribute record.
- The original `stats` object remains temporarily for compatibility; it is not a competing canonical source.
- Open Football player/match objects are derived from the canonical database at runtime rather than stored as a second player database.
- Previous runtime player/team files are retained under `data/k_league_2027/backups/` with the `pre_native_mapping_20261216` suffix.

## Pending work

1. Validate CA/PA meaning and calibration against Open Football's ability model.
2. Replace fixed 4-4-2 slots with club-specific formations and detailed roles.
3. Validate full match behavior across multiple clubs and seeds.
4. Define how FC_Sim condition, injury, development, and career persistence interact with the Open Football player/match lifecycle.
