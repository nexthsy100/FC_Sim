# FC_Sim career training growth through Open Football 2.0

## Runtime flow

1. The minigame awards FC_Sim training XP.
2. The seven-drill profile distributes that XP across primary, secondary and support attributes (50/30/20).
3. `OpenFootballRuntime.apply_career_training` builds the career player from the frozen source profile plus the saved mutable career state.
4. FC_Sim maps each awarded attribute to Open Football `SkillKey` and converts 1 XP to 0.01 `SessionWork` repetitions.
5. Open Football `PlayerTraining::train` creates the official session outcome, coach/facility quality and load effects.
6. FC_Sim replaces the generic drill work with the FC_Sim attribute distribution while retaining the official session quality, then calls `PlayerTrainingResult::apply_to_player`.
7. Open Football's development system applies skill absorption, maturation, positional ceilings, the player's blueprint and potential-ability budget.
8. The resulting `PlayerSkills`, `PlayerDevelopment`, `PlayerAttributes`, `PlayerLoad` and rolling training performance are persisted in `PlayerCareerState`.

## Growth limits and initial ability

- `CareerProfile.source_attributes` remain frozen and are never overwritten by training.
- A new career player's initial current/potential ability values (`fm_ca` / `fm_pa`) are seeded from the position-matched K League runtime-player averages. If no position-matched CA records exist, the fallback is current 50 / potential 65; a missing PA on an otherwise valid record falls back to that record's CA.
- The player is seeded with Open Football's recorded-player development timing. Training dates advance the age curve; the core applies its age plasticity, positional ceilings and potential budget.
- The fixed individual-session baseline currently uses a 60-minute Moderate session, 0.60 facility quality and a neutral 12/20 coaching profile. Club-specific coaching/facility integration can replace these inputs later without changing the skill-growth path.

## Persistence and presentation

- `of_player_skills`: live technical, mental, physical and goalkeeping skill values used by subsequent matches and the player/training UI.
- `of_player_development`: the Open Football blueprint, maturation timing and growth ledger.
- `of_player_training`: rolling session performance and completed-session count.
- `of_player_attributes` and `of_player_load`: official physical, fitness, condition and load effects.
- UI converts Open Football's 1..20 skill scale back to the FC_Sim 1..99 display scale. Training result panels show the measured fractional before/after gain, not the XP ledger as if it were an attribute point.

## Verification

`tools/verify_fc_training_official_growth.gd` exercises all seven drills through the native API, checks actual skill mutation, age-specific maturation input, potential-ability limiting, result data, and skill/development save-reload. `tools/verify_open_football_career_lifecycle.bat` runs it with the existing bounded career lifecycle suite; no full match simulation is required.
