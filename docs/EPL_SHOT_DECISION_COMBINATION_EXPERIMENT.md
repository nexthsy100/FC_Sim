# EPL Shot-Decision Combination Experiment

## Purpose and comparison boundary

This experiment starts from the production Open Football `ShotDecisionParameters::default()` profile:
- `shot_bar_base=0.855`
- `shot_settle_ms=900000`
- `first_time_cost=0.800`
- `stretch_cost=0.450`
- `box_relief=0.220`
- Other range/history parameters remain at production defaults.

The older `candidate_default` profile uses `shot_bar_base=0.800` and is retained only as a historical candidate comparison. It is not the EPL reference and must not be used as the baseline for the new EPL combination results.

The EPL 2025-26 reference is 12.505 shots per team per match (25.01 total shots per match). The offline corpus is a controlled synthetic opportunity matrix for real roster players. Its SHOOT percentage is a share of constructed opportunities, not a match shot count. It cannot be converted to shots per team per match without the real match opportunity arrival rate and distribution. The runner records the EPL target separately and marks direct comparison as not comparable.

## Four-variable factorial design

A complete 2^4 design runs all 16 combinations, including the unchanged reference. Exactly one value is switched for each factor:

| Factor | EPL baseline | Experimental level |
|---|---:|---:|
| `shot_bar_base` | 0.855 | 0.840 |
| `box_relief` | 0.220 | 0.260 |
| `stretch_cost` | 0.450 | 0.350 |
| `first_time_cost` | 0.800 | 0.600 |

The single-factor rows measure each variable's isolated effect from the same 0.855 EPL baseline. The remaining rows expose pairwise and higher-order interactions. The factor levels are experiment settings, not approved new defaults. Do not promote a combination solely because it increases SHOOT counts; inspect PASS/HOLD changes and player/position distribution too.

## Separate settle and history boundaries

Settle and history are deliberately excluded from the 2^4 factorial matrix.

- Settle is replayed at 450,000ms, 900,000ms and 1,200,000ms on both the EPL baseline and the all-four-factor profile using the targeted settle corpus.
- History is replayed with the light and heavy history settings on both the EPL baseline and the all-four-factor profile using the targeted history corpus.
- This keeps settle/history effects isolated while checking whether their direction changes after the four primary factors are combined.
- The boundary corpora are small, targeted synthetic cases. Their output is not a full-corpus frequency estimate.

## Reports

- `Log/shot_player_epl_combo_profiles.csv`: one row per factorial profile, parameters, total SHOOT/PASS/HOLD and deltas.
- `Log/shot_player_epl_combo_players.csv`: player-level counts and deltas from the EPL reference.
- `Log/shot_player_epl_combo_positions.csv`: position-level counts and deltas from the EPL reference.
- `Log/shot_player_epl_single_variable_effects.csv`: one-variable-at-a-time effects from the 0.855 EPL baseline.
- `Log/shot_player_boundary_summary.csv`: separate settle/history boundary summaries.
- `Log/shot_player_epl_combo_lab.txt`: per-profile Rust replay log.

The combination runner replays one profile at a time through the shared production Rust `ShotDecisionMath`, aggregates player/position counts, then deletes its temporary opportunity CSV. It does not retain a multi-million-row expanded profile dump.

## Large artifact compression

The full input and two-profile opportunity details are needed only during replay and aggregation. After every consumer has finished:
- `shot_player_decision_inputs.jsonl` is written as `shot_player_decision_inputs.jsonl.gz`.
- `shot_player_decision_opportunities.csv` is written as `shot_player_decision_opportunities.csv.gz`.

Compression is lossless. The compressor checks decompressed SHA-256, row count and (for CSV) the exact header before removing the uncompressed source. If any check fails, it returns failure and keeps the source file. The gzip file is the full-detail artifact; it is not a reduced-column summary.

## Verification boundary

The unified batch verifier runs Python syntax/self-tests, production Rust gate tests, the offline decision replay, per-player and per-position aggregation, the factorial experiment, separate settle/history boundaries and compression integrity checks. It does not start a match, advance match ticks or modify a career save. Match-level EPL output remains unmeasured until match simulation is explicitly authorized.
