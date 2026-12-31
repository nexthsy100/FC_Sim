# FC_Sim Player Skill → Shot Decision Lab

Run the skill-only audit from the repository root:

```cmd
tools\verify_shot_player_skill_lab.bat
```

The lab reads `data/k_league_2027/runtime_players.json` and processes each
real player at 5, 15, 25 and 35 metres. It records source FM 1–99 values,
mapped Open Football 1–20 values, and the skill-derived selection, execution,
composure, temperament, boldness and body-control components.

## Source parity

- FM source conversion follows `native/src/lib.rs::fm_skill_from_raw`:
  `1 + (clamp(raw, 1, 99) - 1) * (19 / 98)`.
- Attribute-to-Open-Football field mapping follows `build_fm_skills`.
- Selection, execution, body-control and boldness composites follow
  `ShotSkillReads` in
  `vendor/open-football/.../ops/skill/shot_skill.rs`.
- The skill-audit CSV's distance column is in metres. Before execution-band selection,
  the tool converts it to engine units: 1u = 0.125m. Thus 5/15/25/35m
  exercise 40/120/200/280u. Production execution branches are at 30u and 80u.
- Neutral-context boldness holds initiative at 1.0 and the low-condition
  penalty at zero. It is not a live match psychology snapshot.

This is a skill-contribution audit only. It does not calculate the full
Appetite or final SHOOT/PASS/HOLD decision.

## Full player-to-decision replay

The next-stage tool is:

```cmd
tools\verify_shot_player_decision_lab.bat
```

It creates 480 controlled opportunities for every real runtime player,
then sends each player's derived Selection, Execution/Boldness, striking
range, reach, balance and body-control inputs through the shared production
Rust `ShotDecisionMath`. The runtime roster contains 679 records: 661 real
players are included and 18 `is_real_player=false` test entries are excluded.
The same opportunity matrix is replayed against
`candidate_default` and `fc_sim_default_reference`.

Outputs:

- `Log/shot_player_skill_effects.csv`: corrected skill audit.
- `Log/shot_player_decision_effects.csv`: per-player SHOOT/PASS/HOLD totals,
  candidate-vs-reference differences, and explicit `NO_RELEASE_GATE_HOLD`
  counts.
- `Log/shot_player_decision_positions.csv`: position-level aggregates.
- `Log/shot_player_decision_opportunities.csv`: detailed Rust replay rows.
- `Log/shot_player_decision_profiles.csv`: profile-level totals.
- `Log/shot_player_decision_parameter_effects.csv`: one-parameter effects.

The opportunity matrix is deliberately synthetic and controlled, not
match telemetry. It isolates how actual player attributes change decisions
under the same geometry, pressure, first-time, sprint, live pass-gate inputs
and match-settle conditions. The 480 cases include a 20m sample to exercise
the pressured-release distance window. The Rust Appetite/bar/outcome calculation and pure pass-gate predicates use
the shared production math.

## Limits

- Earlier live gates (team/player shooting permission, absolute range cap,
  and real GoalSight lane/angle rejection) are held open in this experiment.
- Pass availability is controlled geometry rather than spatial teammate
  discovery. The version-1 gate model replays the production predicates:
  outlet existence, Decisions-based better-position ratio, strict 12m margin,
  unmarked outlet, the 132u inside-box exclusion, forward-only release,
  comfortable range and immediate pressure. World-space teammate discovery
  and pass-option search remain represented by explicit controlled inputs.
- Risk appetite and bar population are held neutral to isolate player skills.
- Neutral skill calculations assume fresh condition and neutral initiative;
  actual match fatigue, crowd arousal, settledness, form, injury and psychology
  can change effective skills and boldness.
- A saved career state can be supplied to the skill audit with
  `--states path\to\career_state.json`; it must contain a player-ID map or
  `player_states` object with each player's `of_player_skills` overrides.
  The verification batch currently uses the canonical runtime roster unless
  the user explicitly supplies a career-state file.

No match is simulated, no Godot project is launched, no native DLL is rebuilt,
and no career save is modified.


## Targeted settle-window and shot-history boundary replay

The player matrix above intentionally holds shots_so_far=0 and uses only
two match-time samples. It therefore cannot validate the exact settle-window
boundary or the history penalty threshold. The main verification batch now
creates two additional small corpora and replays them through the same
production Rust math:

- Log/shot_player_settle_boundary_inputs.jsonl samples immediately before,
  at, and after 450,000 / 780,000 / 900,000 / 1,200,000 ms. It compares
  candidate_default, the FC_Sim reference, and isolated short/long settle
  profiles.
- Log/shot_player_history_boundary_inputs.jsonl samples shot counts
  0, 12, 13, 15, 16, 18, 19, 25 and 40 after the longest settle window,
  comparing the candidate with isolated light/heavy history profiles.
- Log/shot_player_boundary_summary.csv reports outcome counts and mean
  situational, history, appetite and threshold values at each boundary.

These are targeted synthetic boundary tests, not match telemetry. A changed
appetite or threshold is evidence that a parameter is active; a changed
SHOOT/PASS/HOLD count is stronger evidence that it changes decisions for the
tested inputs. Neither alone proves real-match balance.
