# Independent Shot Decision Experiment Lab

## Goal

Evaluate shot-decision tuning without starting FC_Sim matches. The lab replays
fixed opportunity inputs through the same Rust `ShotDecisionMath` used by the
match engine.

## Run

From the repository root on Windows:

```cmd
tools\verify_shot_decision_lab.bat
```

The verification creates a deterministic 1,320-row synthetic schema-v2 corpus
at `Log/shot_decision_synthetic_v2.jsonl`, then replays it through the shared
Rust calculation.

## Reports

- `Log/shot_decision_profiles.csv`: FC_Sim baseline, the exact arithmetic midpoint
  between the prior FC_Sim defaults and prior candidate, and a conservative new
  proposed candidate compared on identical cases. Open Football is excluded.
- `Log/shot_decision_parameter_effects.csv`: one-parameter-at-a-time changes
  from FC_Sim defaults to the proposed candidate value. Includes outcome-count
  deltas, decision flips, and mean appetite/threshold deltas.
- `Log/shot_decision_synthetic_v2.jsonl`: exact synthetic input records.
  When `baseline_outcome` is omitted, the Rust runner derives it using the
  production FC_Sim default parameters.

## Interpretation limits

The generated corpus is a deterministic, stratified experiment fixture, not
observed match telemetry and not a probability-calibrated model of real match
situations. It is useful for identifying formula direction, parameter
sensitivity, and interactions under controlled inputs. It cannot by itself
establish realistic match shot rates or prove an optimal balance.

The profile comparison tests exactly three settings groups and excludes Open Football entirely. The midpoint values are arithmetic means of the prior FC_Sim defaults and prior candidate values. The new proposed candidate is a conservative experiment proposal, not an empirically optimized setting. The parameter-effects report
isolates one parameter at a time; it does not measure higher-order interactions.
The next calibration step is to refine scenario weights and add targeted
interaction sweeps using approved assumptions, while retaining the synthetic
source label. No match simulation, native DLL rebuild, or game-state mutation
is part of this workflow.
