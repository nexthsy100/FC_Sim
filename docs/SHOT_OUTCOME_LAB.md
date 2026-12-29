# Shot Outcome Lab — input contract and implementation gate

## Purpose

Extend the existing 661-player / 480-scenario shot-decision experiment into a separate outcome experiment without running a full FC_Sim match. The first implementation gate is data integrity: the outcome lab must not fabricate a goalkeeper, shot type, shot geometry, fatigue state, or pressure counts that the current decision corpus does not contain.

## Confirmed production models

- `ShotSkillProfile::from_player` and `ShotSkillProfile::expected_xg` in `vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/skill/shot_skill.rs` are the production shot-quality / xG source.
- `GoalkeeperSkillProfile::from_player` and `GoalkeeperSkillProfile::save_probability` in `vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/skill/goalkeeper_skill.rs` are the production keeper-skill / save-probability source.
- `ShotType::xg_multiplier` in `.../attacking/xg.rs` differentiates headers, one-v-ones, cutbacks, rebounds and dead balls.
- These are context-dependent profiles built from `MatchPlayer` / `StateProcessingContext`; the scalar decision corpus does not currently contain enough information to call them faithfully.

## Corpus enrichment

The player-decision corpus now includes `attacker_source_skills`, a snapshot of the source attributes used for the decision calculation. This is additive and does not change the existing decision math or profile counts.

## Missing outcome inputs (must be supplied, not guessed)

- Opponent goalkeeper identity and the keeper's fatigue/condition context.
- Shot type (foot, header, volley, one-v-one, cutback, rebound, penalty, direct free kick).
- Shot clarity and whether the shooter has a clear shot.
- Actual pressure counts within 5u and 10u; a continuous decision-pressure scalar is not equivalent.
- Keeper distance / position and shot difficulty / trajectory context.
- Stable row-level link between each Rust decision result and its original opportunity key.

The runtime roster does contain goalkeeper source attributes, but the current scenario corpus has no opponent-team or opponent-goalkeeper assignment. Merely finding 49 goalkeeper records does not establish which keeper faces a given shot.

## Outcome semantics

The outcome lab must keep expected goals (xG) separate from sampled goals. A Bernoulli draw from xG may be used only as a clearly labelled population-conversion proxy; it must not be reported as an engine-equivalent save / block / off-target classification. A genuine engine-equivalent outcome replay must call the production shooter and goalkeeper profiles with their required match context.

## Verification

Run:

```cmd
python tools/shot_player_decision_corpus.py --self-test
python tools/shot_player_decision_corpus.py --output Log/shot_player_decision_inputs.jsonl
python tools/shot_outcome_lab/audit_inputs.py
```

The audit exits non-zero only for corrupt/inconsistent roster or corpus data. Missing outcome context is reported as `OUTCOME_READY=NO` / `BLOCKED`, not disguised as a successful outcome simulation. No full match simulation, Godot launch, native rebuild, or main-branch merge is performed.
