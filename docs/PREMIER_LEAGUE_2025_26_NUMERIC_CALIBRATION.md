# Premier League 2025-26 Numeric Calibration

FC_Sim uses the completed 2025-26 English Premier League season as its
reference target. This is a numeric parameter update only: no match was
simulated as part of this change.

## Reference rates

| Metric | League value |
|---|---:|
| Matches | 380 |
| Total shots per match (both teams) | 25.01 |
| Shots per team per match | 12.505 |
| Total goals per match (both teams) | 2.75 |
| Goals per team per match | 1.375 |
| Goals per shot | 0.109956 (10.9956%) |

The per-team values are half the match totals. Goals per shot is
2.75 / 25.01. It is a pooled descriptive ratio, not an individual-shot
probability model.

## Numeric values applied

- Live shot selection base: **0.855** (previously 0.820).
- The existing source calibration curve recorded 13.2 shots/team at 0.840
  and 11.5 shots/team at 0.880. Linear interpolation to 12.505 gives
  0.85635; the settings slider's 0.005 step selects 0.855. This predicts
  approximately 12.56 shots/team from that historical local slope; it is
  not a new measured match result.
- Open-play shot-quality multiplier: **1.10x**, translating the code's
  documented 0.10 xG/shot reference to a 0.11 target scale.
- On-target skill multiplier: **33.0 / 30.7 = 1.0749x**, using the
  source's documented 30.7% baseline and the 33% reference target.
- Player-skill ordering and the separate penalty/direct-free-kick xG
  branches are preserved. Existing clamps still apply.

## Applying to saved settings

The MatchBalanceSettings system now defaults to 0.855 and migrates an older
user://match_balance.cfg once to profile version 2. The migration changes
only shot_bar_base; all other saved balance values are retained. Users can
subsequently change the slider normally.

## Verification boundary

The source and numeric defaults are updated, but the actual match-level
outputs (25.01 shots and 2.75 goals) are **not claimed as achieved**. The
0.855 value is an interpolation from previously recorded shot-volume
measurements; the 1.10x and 1.0749x execution factors are numeric
calibrations, not newly measured match outcomes. The real-player offline decision lab uses the same EPL-calibrated FC_Sim
default (0.855) as its reference profile. Its candidate profile is a separate
experimental comparison and must not be described as the shipped EPL setting.
The lab's synthetic opportunity share is not a shots-per-team-per-match rate:
there is no defensible conversion without real match opportunity frequency and
distribution. The EPL target is therefore retained as an explicit reference,
not inferred from the 317,280 controlled opportunities.

The player corpus now constructs release-gate cases inside the production
predicate's valid interval (132 engine units < distance <= comfortable range),
and the Rust replay refuses to pass if zero release-eligible inputs are present.
Players whose comfortable range does not exceed 132 units correctly cannot
produce a valid release case. The runner reports eligible gate input counts.

Verification must be limited
to Python corpus/self-tests, Rust unit tests and offline replay, Godot settings
smoke checks and a native Release build. Do not run a match simulation for this
task. The EPL match averages remain targets until actual match telemetry is
explicitly authorized and collected.
