# FC_Sim Player Skill → Shot Decision Lab

Run from the repository root:

```cmd
tools\verify_shot_player_skill_lab.bat
```

The lab reads `data/k_league_2027/runtime_players.json` and processes each real
player at 5, 15, 25 and 35 metres. It records the source FM Blog 1–99 values,
the mapped Open Football 1–20 values, and the skill-derived shot-selection,
execution, composure, temperament, boldness and body-control components.

## Source parity

- FM source conversion is copied from `native/src/lib.rs::fm_skill_from_raw`:
  `1 + (clamp(raw, 1, 99) - 1) * (19 / 98)`.
- Attribute-to-Open-Football field mapping follows `build_fm_skills`.
- Selection, execution, body-control and boldness composites follow
  `ShotSkillReads` in `vendor/open-football/.../ops/skill/shot_skill.rs`.
- The execution composite uses the production engine distance units; the 5/15/25/35m\nrows therefore exercise 40/120/200/280u respectively. The neutral-context\nboldness calculation holds initiative at 1.0 and
  low-condition penalty at 0. It is not a live match psychology snapshot.
- The output is a skill-contribution audit, not a complete Appetite or
  SHOOT/PASS/HOLD replay. Actual urge, situation, release gate, opportunity
  spread and team risk are contextual inputs and are not fabricated here.

## Career-save overrides

To inspect career players using saved Open Football skills rather than only
the canonical roster source attributes, pass a JSON file whose root is either
the player-state map keyed by player ID or an object containing
`player_states`. Each player's `of_player_skills` object overrides the
source-derived technical/mental/physical values, matching the merge order in
`build_fm_player_for_selection`.

```cmd
py -3 tools\shot_player_skill_lab.py --states path\to\career_state.json --output Log\shot_player_skill_effects.csv
```

Fatigue/effective-skill transforms are not applied by this offline audit.
No match is simulated, no Godot project is launched, no native DLL is rebuilt,
and no career save is modified.
