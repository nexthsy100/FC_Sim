# FC_Sim Shot Decision Replay System

## Purpose

Provide a deterministic, offline way to compare shot-decision parameter values against the same captured in-match opportunities. A parameter experiment must not require another full match.

This system is diagnostic/test-only. It must not change production match decisions, player state, ball state, RNG state, or match timing.

## Current source baseline

The current decision path is in
`vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/attacking/forward_shot_decision.rs`.

The live decision is not just `shot_bar_base`: it includes hard gates, sight gates, appetite factors, distance relief, a possession-stable spread, and the better-placed teammate/pass path. Existing `HelperDiag` already groups repeated ticks into possession opportunities and records appetite, threshold, factors, and outcomes in memory. Its current trace is Hold-focused and does not yet provide a durable, complete replay dataset.

## Required architecture

### A. Capture (one real baseline match)

At the actual decision point, capture one record per unique possession opportunity. Repeated per-tick evaluations update the same record; they must not create extra test cases.

Each record must contain:
- stable opportunity key, match/session identifier, timestamp, player/caller identifiers;
- decision eligibility and rejection reason, so hard-gate/sight-gate cases are not mistaken for appetite-vs-threshold suppression;
- immutable decision inputs needed to recompute the supported formulas (not only their already-multiplied result);
- baseline parameter values and the exact baseline intermediate values;
- baseline final outcome: Shoot, Pass, or Hold, plus whether a better-placed outlet existed;
- source/build identity and schema version.

Capture must be bounded and deterministic. It must include Shoot, Pass, and Hold outcomes, not only the most suppressed cases. Export must be machine-readable JSONL (one complete record per line) to the existing `Log` directory at match end. No per-tick verbose dump.

### B. Pure replay evaluator

The replay evaluator accepts a captured record plus an explicit parameter set and returns:
- recomputed appetite and threshold;
- each contributing factor and the before/after delta;
- decision outcome under the same recorded outlet/gate conditions;
- whether the decision changed relative to the baseline.

It must use the same production calculation functions as the live decision path. Do not maintain a second copy of the formula in a test-only implementation. Refactor only pure math into shared functions; keep context reads and world queries in the live adapter.

### C. Batch comparison

Run every record against:
1. captured baseline values (must reproduce the recorded baseline result);
2. one or more candidate parameter sets.

Report counts and rates for unique opportunities, with breakdowns by distance band, caller/role, and outcome:
- Shoot / Pass / Hold counts;
- decision flips (Hold→Shoot, Pass→Shoot, Shoot→Hold, etc.);
- mean and percentile appetite/threshold/gap;
- opportunities excluded by hard gates or sight gates;
- candidate impact by parameter and by context.

The report must distinguish a changed numeric threshold from an actual outcome flip. It must never count repeated ticks as independent opportunities.

### D. Regression guarantees

- Baseline replay must reproduce every captured baseline numeric result within a documented floating-point tolerance and exactly reproduce the baseline outcome.
- Replaying the same fixture twice must produce byte-stable ordered results.
- Changing a parameter must not mutate the fixture or affect another case.
- Invalid/out-of-range parameter values must fail validation rather than silently becoming defaults.
- The test harness must not start a match, advance the match clock, or save career/match results.

## Parameter coverage

Supported replay settings (schema v2):
- `shot_bar_base`, `shot_settle_ms`
- `first_time_cost`, `stretch_cost`
- `box_relief`, `close_range_relief`, `long_range_relief`, `long_range_floor`
- shot-history start count, per-shot penalty, and floor

Schema v2 already carries the raw first-time, stretched, physical-balance, distance, clock, and shots-so-far inputs. The Rust replay now passes profile values into the same pure production functions used by the live adapter. The adapter's current defaults remain unchanged; candidate profiles are offline counterfactuals only.

## Implementation stages

1. **Capture schema and exporter:** versioned JSONL, one record per unique opportunity, all three outcomes, bounded collection.
2. **Shared pure evaluator:** implemented in `core::shot_decision_math::ShotDecisionMath`; the live adapter and offline Rust runner now call the same calculations.
3. **Fixture replay tests:** the runner checks the default `0.820 / 900000 ms` baseline outcomes against the fixture and fails on mismatches. A real anonymized match fixture and broader numeric tolerance checks remain future work.
4. **Parameter matrix report:** implemented in the standalone Rust runner; writes candidate counts, rates, flips and mean appetite/threshold to `Log`.
5. **Runtime verification:** pending execution of `tools\\verify_shot_decision_lab.bat` on Windows. A real match is still not required for the focused offline verification.

## Implementation status

### Stage 1 partial — in-memory capture snapshot API

The existing `HelperDiag` opportunity aggregation now has:
- a bounded capture ceiling of 20,000 unique opportunity records;
- a dropped-record counter when that ceiling is reached;
- a deterministic, sorted JSONL snapshot method covering outcome codes 1=Shoot, 2=Pass, and 3=Hold;
- terminal appetite and threshold values captured at the final outcome update, in addition to aggregate max/min/gap values.

This is an API inside the `match-logs` diagnostic feature, not yet an automatically persisted `Log/*.jsonl` artifact. The match-end caller/export path still needs to invoke the snapshot and write it to the configured log directory. No runtime or compiler verification has been claimed for this change.

Schema v1 is deliberately marked as a diagnostic snapshot rather than a complete replay fixture. It does not preserve every raw input required to recompute all appetite terms, nor does it capture hard-gate and sight-gate rejections. It remains suitable only for the legacy Shot Bar threshold-only experiment. Schema v2 carries the reached-roll raw/context inputs needed by the shared Rust evaluator for the full tuning profile; it still does not replay upstream eligibility gates or rediscover outlets.

## Non-goals

- No automatic tuning or automatic selection of a “best” value.
- No changing balance defaults as part of building the harness.
- No full-match simulation for each candidate.
- No gameplay behavior change from diagnostic capture or replay.
- No GitHub Actions unless explicitly approved.


## Offline calculator — legacy Python mirror

`tools/shot_decision_lab.py` is a standalone Python standard-library program retained for backwards-compatible syntax and self-tests. It does not load the match engine, initialize a match, advance time, or write career/match state. Its formulas are a provisional mirror only; use the standalone Rust runner below as the authoritative replay because it calls the same production functions as the live engine.

The first Python slice supported `shot_bar_base` only. Schema v2 later added a mirrored Appetite/Settle calculation, but those Python calculations are not parity-certified.

Before a JSONL record is used, the program checks that bar_shape * bar_level * bar_population (including the production floor) reconstructs final_threshold within 0.00015. Records whose component snapshot came from a different tick are rejected instead of producing misleading counterfactuals.

Usage:

    py -3 tools/shot_decision_lab.py --self-test
    py -3 tools/shot_decision_lab.py --interactive
    py -3 tools/shot_decision_lab.py --input Log\shot_opportunities.jsonl --bars 0.760,0.820,0.900 --output Log\shot_decision_compare.csv

The interactive mode accepts one captured appetite, bar shape, population scale and baseline outcome. Batch mode uses one fixed JSONL dataset for every candidate and writes counts, rates, flips and mean appetite-to-threshold gap to CSV.

Python-specific limitations:
- Python mirrors formulas and must not be used to certify engine parity.
- Schema-v1 component checks apply only to its threshold-only replay.
- The full match-end JSONL exporter is still not connected, and schema-v2 does not yet capture upstream hard/sight-gate rejections or independently rediscover pass outlets.
- This is a command-line tool, not a Godot settings screen or GUI.

No balance default was changed as part of this implementation.


## Schema v2 — appetite and settle-time counterfactuals

The calculator now also accepts schema-v2 input records. Unlike schema v1, these records provide the reached-roll decision inputs needed to rebuild the appetite rather than importing a precomputed final_appetite.

Required numeric inputs:
- distance, angle_clarity, angle_quality, corridor_clarity, reach
- stretched, physical_balance, first_time, sight_cover, pressure
- selection, boldness, risk, striking_range, shots_so_far
- spread, bar_population, match_time_ms

Required decision context:
- baseline_outcome: the actual recorded result (SHOOT, PASS, or HOLD)
- better_placed, release_eligible
- opponent_recently_conceded, own_recently_conceded

boldness is the combined temperament factor after flair/composure/execution, initiative and low-condition adjustments. reach, sight values, and bar_population are the engine's already-computed context outputs. The calculator reconstructs poise, urge, discernment, desire, settle situational factor, shot-history factor, distance relief, threshold and the final reached-roll decision.

Run the example:

    py -3 tools\shot_decision_lab.py --input tools\examples\shot_decision_inputs_v2.example.jsonl --bars 0.760,0.820,0.900 --settles 0,450000,900000,1200000 --output Log\shot_decision_compare.csv

Schema-v2 comparisons hold the exact same opportunity inputs fixed across every candidate pair. --settles accepts values from 0 to 1,800,000 ms. Schema-v1 data cannot vary settle time because it does not contain the underlying clock and situational inputs.

Important scope boundary: this is a replay of opportunities that have already reached the appetite-vs-bar roll. It does not generate new opportunities, reproduce upstream hard/sight rejection gates, compute the geometric sight inputs, or search the match grid for a new pass outlet. better_placed and release_eligible are captured booleans. Therefore this isolates decision-parameter effects on a fixed opportunity set; it is not a substitute for a final full-match validation.

The Python implementation is a legacy provisional mirror and is not the parity authority. The authoritative profile comparison is the Rust runner and its shared production math. The pure calculation path has now been extracted into `vendor/open-football/src/core/src/shot_decision_math.rs`. The live `ForwardShot` adapter and the standalone Rust CLI both call this same `ShotDecisionMath` implementation for poise, urge, appetite, situational/settle factor, desire, shot-history penalty, range relief, threshold, and reached-roll outcome.

The standalone runner is `tools/shot_decision_lab_rs`; it reads schema-v2 JSONL and writes a deterministic three-profile comparison CSV without starting a match. Run it with `--profiles all` to include all named profiles. It deliberately accepts context values already resolved by the live adapter (for example `boldness`, `reach`, `bar_population`, `better_placed`, and `release_eligible`). It does not invent new opportunities or redo world/grid queries.

Run the combined verification with:

    tools\\verify_shot_decision_lab.bat

The verifier runs the legacy Python syntax/self-test for backwards compatibility, focused Rust unit tests for the shared production math (including parameterized tuning terms), and the standalone Rust replay for all three named profiles against the fixed schema-v2 example. It writes `Log\\shot_decision_profiles.csv`. The Rust test/replay steps have not yet been executed on the user's Windows machine, so parity is implemented in source but remains pending runtime verification.


## Shared Rust production math — implementation added

The live engine and offline replay now share the same production functions in `core::shot_decision_math::ShotDecisionMath`. The engine retains world/context acquisition; the pure module owns the calculations that can be replayed from a fixed record. The standalone CLI links the same `core` crate instead of reimplementing the formulas in Python.

The schema-v2 Rust replay supports all nine tuning groups above. The CLI compares three named profiles against the exact same opportunity rows: Open Football baseline (`0.785` shot bar), FC_Sim baseline (`0.820`), and the proposed candidate profile. It reports overall Shoot/Pass/Hold counts, flip types, baseline mismatches, mean appetite/threshold, and three distance bands. The FC_Sim profile is checked against each fixture's recorded baseline outcome. The candidate profile is an experimental hypothesis, not an automatically selected optimum.

Completion criteria:
- focused shared-math Rust tests pass;
- the standalone Rust CLI compiles and replays the schema-v2 fixture;
- candidate matrix is written to `Log\\shot_decision_shared.csv`;
- no match simulation or native DLL rebuild is needed for the offline calculator.


## Three-profile comparison — expanded tuning

The Rust profile matrix applies these profiles to every row in the same fixture:

| Parameter | Open Football | FC_Sim | Proposed candidate |
|---|---:|---:|---:|
| SHOT_BAR_BASE | 0.785 | 0.820 | 0.760 |
| SHOT_SETTLE_MS | 900000 | 900000 | 600000 |
| FIRST_TIME_COST | 0.800 | 0.800 | 0.600 |
| STRETCH_COST | 0.450 | 0.450 | 0.350 |
| BOX_RELIEF | 0.220 | 0.220 | 0.260 |
| CLOSE_RANGE_RELIEF | 0.450 | 0.450 | 0.550 |
| LONG_RANGE_RELIEF | 0.140 | 0.140 | 0.180 |
| LONG_RANGE_FLOOR | 0.200 | 0.200 | 0.150 |
| history start / step / floor | 14 / 0.040 / 0.350 | 14 / 0.040 / 0.350 | 16 / 0.030 / 0.450 |

The candidate values are a first controlled experiment, not a claim that these settings are optimal. The example fixture currently contains only two synthetic opportunities; its CSV is a pipeline smoke-test result, not match-level evidence. Use a real captured match fixture before drawing conclusions about actual shot frequency.
