//! Offline shot-outcome calculation built from the same production shot profile
//! and goalkeeper physics save curve used by the match engine.
//!
//! This is a conditional outcome calculator, not a match simulator. It requires
//! the exact save-model terms measured by the live trajectory/reach path; it
//! never invents a scalar `shot_difficulty` from distance or player ratings.

use crate::r#match::engine::ball::ball::contest::save::SaveModel;
use crate::r#match::MatchPlayer;
use crate::r#match::player::strategies::players::{ShotSkillInputs, ShotSkillProfile};
use crate::r#match::player::strategies::players::ops::skill_composites as sc;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct LiveSaveModelInputs {
    /// Actual gap / reach from `shot_save_reach`, clamped by the live resolver.
    pub reach_ratio: f32,
    /// `SaveModel::speed_penalty(ball_speed, scaled_reflexes)`.
    pub speed_penalty: f32,
    /// Contact settle computed from the shot's observed flight and readiness.
    pub settle: f32,
    /// Shooter threat cached on the actual shot target.
    pub shooter_threat: f32,
    /// Match environment goalkeeper-handling modifier.
    pub environment_handling_delta: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ShotOutcomeCategory {
    Goal,
    Save,
    Block,
    OffTarget,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ShotOutcomeInput {
    pub distance: f32,
    pub has_clear_shot: bool,
    pub save: LiveSaveModelInputs,
    /// Effective `gk_shot_stopping` composite derived from the live goalkeeper.
    pub goalkeeper_skill: f32,
    /// Must come from the resolved shot trajectory, not the requested aim point.
    pub on_target: Option<bool>,
    /// Must come from the live block resolver when a block occurred.
    pub blocked: Option<bool>,
    /// Controlled [0, 1) draw supplied by the caller for reproducibility.
    pub outcome_roll: f32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ShotOutcomeResult {
    /// Production ShotSkillProfile expected_xg; not a sampled goal rate.
    pub xg: f32,
    /// The exact production SaveModel probability, conditional on a reachable
    /// keeper contact. It is not GoalkeeperSkillProfile::save_probability.
    pub save_probability: f32,
    pub goal_probability_on_target: f32,
    /// None when trajectory/block facts were not supplied.
    pub category: Option<ShotOutcomeCategory>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ShotOutcomeError {
    InvalidDistance,
    InvalidOutcomeRoll,
    InvalidSaveInputs,
}

impl ShotOutcomeError {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::InvalidDistance => "distance must be finite and non-negative",
            Self::InvalidOutcomeRoll => "outcome_roll must be finite and in [0, 1)",
            Self::InvalidSaveInputs => "live save-model inputs are outside valid finite ranges",
        }
    }
}

/// Calculate xG and the conditional save/goal outcome using production math.
///
/// The caller must obtain `LiveSaveModelInputs` from the actual live save path.
/// In particular, `reach_ratio`, speed penalty and settle are trajectory-derived;
/// a guessed `shot_difficulty` is deliberately not accepted.
/// Stable FNV-1a draw for an opportunity key and experiment seed. This keeps
/// reruns and A/B profiles aligned without depending on row order or thread scheduling.
pub struct ShotOutcomeMath;

impl ShotOutcomeMath {
    /// Build both production profiles from the actual match players at the
    /// supplied shot minute. Player skill/condition changes therefore flow
    /// through the same EffectiveSkill and skill-composite readers as a match.
    pub fn evaluate_from_players(
        shooter: &MatchPlayer,
        goalkeeper: &MatchPlayer,
        shot_inputs: &ShotSkillInputs,
        save_inputs: LiveSaveModelInputs,
        on_target: Option<bool>,
        blocked: Option<bool>,
        outcome_roll: f32,
    ) -> Result<ShotOutcomeResult, ShotOutcomeError> {
        let shot_profile = ShotSkillProfile::from_player(shooter, shot_inputs);
        let goalkeeper_skill = sc::gk_shot_stopping(goalkeeper, shot_inputs.minute);
        let input = ShotOutcomeInput {
            distance: shot_inputs.distance,
            has_clear_shot: shot_inputs.has_clear_shot,
            save: save_inputs,
            goalkeeper_skill,
            on_target,
            blocked,
            outcome_roll,
        };
        Self::evaluate_shot_outcome(&shot_profile, input)
    }

    pub fn deterministic_outcome_roll(opportunity_key: &str, experiment_seed: u64) -> f32 {
    let mut hash = 0xcbf29ce484222325u64 ^ experiment_seed;
    for byte in opportunity_key.as_bytes() {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x100000001b3);
    }
    // Use 24 high bits so the result is exactly representable as an f32
    // fraction in [0, 1), independent of platform float formatting.
        ((hash >> 40) as u32) as f32 / 16_777_216.0
    }

    pub fn evaluate_shot_outcome(
    shot_profile: &ShotSkillProfile,
    input: ShotOutcomeInput,
) -> Result<ShotOutcomeResult, ShotOutcomeError> {
    if !input.distance.is_finite() || input.distance < 0.0 {
        return Err(ShotOutcomeError::InvalidDistance);
    }
    if !input.outcome_roll.is_finite() || !(0.0..1.0).contains(&input.outcome_roll) {
        return Err(ShotOutcomeError::InvalidOutcomeRoll);
    }
    let s = input.save;
    if !s.reach_ratio.is_finite()
        || !(0.0..=1.0).contains(&s.reach_ratio)
        || !s.speed_penalty.is_finite()
        || !s.settle.is_finite()
        || !input.goalkeeper_skill.is_finite()
        || !(0.0..=1.0).contains(&input.goalkeeper_skill)
        || !s.shooter_threat.is_finite()
        || !(0.0..=1.0).contains(&s.shooter_threat)
        || !s.environment_handling_delta.is_finite()
    {
        return Err(ShotOutcomeError::InvalidSaveInputs);
    }

    let xg = shot_profile.expected_xg(input.distance, input.has_clear_shot);
    let save_probability = SaveModel::save_probability(
        s.reach_ratio,
        s.speed_penalty,
        s.settle,
        input.goalkeeper_skill,
        s.shooter_threat,
        s.environment_handling_delta,
    );
    let category = match (input.blocked, input.on_target) {
        (Some(true), _) => Some(ShotOutcomeCategory::Block),
        (Some(false), Some(false)) => Some(ShotOutcomeCategory::OffTarget),
        (Some(false), Some(true)) => Some(if input.outcome_roll < save_probability {
            ShotOutcomeCategory::Save
        } else {
            ShotOutcomeCategory::Goal
        }),
        _ => None,
    };

    Ok(ShotOutcomeResult {
        xg,
        save_probability,
        goal_probability_on_target: 1.0 - save_probability,
        category,
    })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::r#match::player::strategies::players::ShotSkillProfile;
    use crate::r#match::player::strategies::players::ops::xg::ShotType;

    fn shot_profile() -> ShotSkillProfile {
        ShotSkillProfile {
            selection_skill: 0.5,
            execution_skill: 0.6,
            composure_skill: 0.6,
            body_control: 0.7,
            placement_skill: 0.6,
            power_skill: 0.6,
            shot_quality_multiplier: 1.0,
            on_target_skill_multiplier: 1.0,
            random_error_scale: 1.0,
            miskick_probability: 0.02,
            poor_penalty: 0.0,
            elite_lift: 0.0,
            technique_curve: 0.5,
            shooting_condition_mult: 1.0,
            low_condition_penalty: 0.0,
            pressure_penalty: 0.0,
            contact_drag: 0.0,
            shot_type: ShotType::FootOpenPlay,
        }
    }

    fn input() -> ShotOutcomeInput {
        ShotOutcomeInput {
            distance: 88.0,
            has_clear_shot: true,
            save: LiveSaveModelInputs {
                reach_ratio: 0.4,
                speed_penalty: 0.08,
                settle: 0.02,
                shooter_threat: 0.5,
                environment_handling_delta: 0.0,
            },
            goalkeeper_skill: 0.55,
            on_target: Some(true),
            blocked: Some(false),
            outcome_roll: 0.5,
        }
    }

    #[test]
    fn uses_production_xg_and_live_save_probability_within_probability_bounds() {
        let result = ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), input()).unwrap();
        assert!((0.0..=1.0).contains(&result.xg));
        assert!((0.0..=1.0).contains(&result.save_probability));
        assert!((0.0..=1.0).contains(&result.goal_probability_on_target));
        assert!((result.save_probability + result.goal_probability_on_target - 1.0).abs() < 1e-6);
        assert!(matches!(result.category, Some(ShotOutcomeCategory::Save | ShotOutcomeCategory::Goal)));
    }

    #[test]
    fn categories_require_resolved_trajectory_and_block_facts() {
        let mut value = input();
        value.on_target = None;
        value.blocked = None;
        assert_eq!(ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value).unwrap().category, None);
        value.blocked = Some(true);
        assert_eq!(ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value).unwrap().category, Some(ShotOutcomeCategory::Block));
        value.blocked = Some(false);
        value.on_target = Some(false);
        assert_eq!(ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value).unwrap().category, Some(ShotOutcomeCategory::OffTarget));
    }

    #[test]
    fn outcome_sampling_is_reproducible_and_respects_save_probability() {
        let mut value = input();
        value.outcome_roll = 0.0;
        let first = ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value).unwrap();
        let second = ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value).unwrap();
        assert_eq!(first, second);
        assert_eq!(first.category, Some(ShotOutcomeCategory::Save));
        value.outcome_roll = 0.999_999;
        let last = ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value).unwrap();
        assert_eq!(last.category, Some(ShotOutcomeCategory::Goal));
    }

    #[test]
    fn stable_keyed_draw_is_repeatable_and_order_independent() {
        let a = ShotOutcomeMath::deterministic_outcome_roll("player-42-opportunity-7", 2027);
        let b = ShotOutcomeMath::deterministic_outcome_roll("player-42-opportunity-7", 2027);
        let c = ShotOutcomeMath::deterministic_outcome_roll("player-42-opportunity-8", 2027);
        let d = ShotOutcomeMath::deterministic_outcome_roll("player-42-opportunity-7", 2028);
        assert_eq!(a, b);
        assert_ne!(a, c);
        assert_ne!(a, d);
        assert!((0.0..1.0).contains(&a));
    }

    #[test]
    fn rejects_missing_or_invalid_physics_inputs_instead_of_imputing() {
        let mut value = input();
        value.save.reach_ratio = f32::NAN;
        assert_eq!(ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value), Err(ShotOutcomeError::InvalidSaveInputs));
        value = input();
        value.outcome_roll = 1.0;
        assert_eq!(ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value), Err(ShotOutcomeError::InvalidOutcomeRoll));
        value = input();
        value.distance = -1.0;
        assert_eq!(ShotOutcomeMath::evaluate_shot_outcome(&shot_profile(), value), Err(ShotOutcomeError::InvalidDistance));
    }
}
