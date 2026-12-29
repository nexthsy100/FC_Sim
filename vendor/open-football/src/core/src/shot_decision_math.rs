//! Pure shot-decision calculations shared by the live match engine and offline replay.
//!
//! Keep world queries and player/context reads in the live adapter. Every formula
//! that can be replayed from a fixed opportunity belongs here.

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ShotRollOutcome {
    Shoot,
    Pass,
    Hold,
}

#[derive(Clone, Copy, Debug)]
pub struct ShotDecisionParameters {
    pub shot_bar_base: f32,
    pub shot_settle_ms: u64,
}

#[derive(Clone, Copy, Debug)]
pub struct ShotDecisionInput {
    pub distance: f32,
    pub angle_clarity: f32,
    pub angle_quality: f32,
    pub corridor_clarity: f32,
    pub reach: f32,
    pub stretched: f32,
    pub physical_balance: f32,
    pub first_time: f32,
    pub sight_cover: f32,
    pub pressure: f32,
    pub selection: f32,
    /// Combined temperament/initiative/condition factor produced by the live adapter.
    pub boldness: f32,
    pub risk: f32,
    pub striking_range: f32,
    pub shots_so_far: u32,
    pub spread: f32,
    pub bar_population: f32,
    pub match_time_ms: u64,
    pub opponent_recently_conceded: bool,
    pub own_recently_conceded: bool,
    pub better_placed: bool,
    /// The live adapter must include all release gates in this value.
    pub release_eligible: bool,
}

#[derive(Clone, Copy, Debug)]
pub struct ShotDecisionResult {
    pub poise: f32,
    pub urge: f32,
    pub desire: f32,
    pub situational: f32,
    pub shot_history: f32,
    pub appetite: f32,
    pub range_ease: f32,
    pub threshold: f32,
    pub outcome: ShotRollOutcome,
}

pub struct ShotDecisionMath;

impl ShotDecisionMath {
    const RELIEF_REFERENCE_BASE: f32 = 0.520;
    const STRETCH_COST: f32 = 0.45;
    const FIRST_TIME_COST: f32 = 0.8;
    const LONG_RANGE_RELIEF: f32 = 0.14;
    const LONG_RANGE_FLOOR: f32 = 0.20;
    const CLOSE_RANGE_RELIEF: f32 = 0.45;
    const THROUGH_ON_GOAL_LIFT: f32 = 0.45;
    const BOX_RELIEF: f32 = 0.22;
    const TARGET_SIZE_WEIGHT: f32 = 0.33;
    const CORRIDOR_FLOOR_FAR: f32 = 0.15;
    const CORRIDOR_FLOOR_NEAR: f32 = 0.85;
    const CORRIDOR_FLOOR_SPAN: f32 = 176.0;
    const DESIRE_NEAR: f32 = 0.08;
    const DESIRE_FAR: f32 = 0.70;
    const POINT_BLANK_SPAN: f32 = 100.0;

    #[inline]
    pub fn poise(stretched: f32, physical_balance: f32, first_time: f32) -> f32 {
        ((1.0 - stretched * Self::STRETCH_COST)
            * (0.80 + physical_balance * 0.20)
            * (1.0 - first_time * Self::FIRST_TIME_COST))
            .clamp(0.0, 1.0)
    }

    #[inline]
    pub fn situational_factor(
        match_time_ms: u64,
        settle_window_ms: u64,
        opponent_recently_conceded: bool,
        own_recently_conceded: bool,
    ) -> f32 {
        let mut situational = 1.0_f32;
        if opponent_recently_conceded {
            situational *= 0.85;
        }
        if own_recently_conceded {
            situational *= 0.78;
        }
        if match_time_ms < settle_window_ms {
            let progress = match_time_ms as f32 / settle_window_ms.max(1) as f32;
            situational *= 0.55 + 0.45 * progress;
        }
        situational
    }

    #[inline]
    pub fn desire(distance: f32, striking_range: f32, risk: f32) -> f32 {
        let speculative = (distance / striking_range.max(1.0)).clamp(0.0, 1.0);
        (1.0 + (risk.clamp(0.0, 1.0) - 0.5)
            * (Self::DESIRE_NEAR + (Self::DESIRE_FAR - Self::DESIRE_NEAR) * speculative))
            .clamp(0.55, 1.45)
    }

    #[inline]
    pub fn shot_history(shots_so_far: u32) -> f32 {
        if shots_so_far > 14 {
            (1.0 - (shots_so_far - 14) as f32 * 0.04).clamp(0.35, 1.0)
        } else {
            1.0
        }
    }

    #[inline]
    pub fn urge(
        distance: f32,
        angle_clarity: f32,
        angle_quality: f32,
        corridor_clarity: f32,
        reach: f32,
        poise: f32,
        sight_cover: f32,
        pressure: f32,
    ) -> f32 {
        let target_size = angle_clarity.clamp(0.0, 1.0).powf(Self::TARGET_SIZE_WEIGHT);
        let near = 1.0 - (distance / Self::CORRIDOR_FLOOR_SPAN).clamp(0.0, 1.0);
        let corridor_floor = Self::CORRIDOR_FLOOR_FAR
            + (Self::CORRIDOR_FLOOR_NEAR - Self::CORRIDOR_FLOOR_FAR) * near;
        let corridor = corridor_floor + (1.0 - corridor_floor) * corridor_clarity;
        let clear_run = 1.0
            + (1.0 - sight_cover).clamp(0.0, 1.0) * Self::THROUGH_ON_GOAL_LIFT;
        (target_size
            * angle_quality.powf(0.45)
            * corridor
            * reach
            * poise
            * clear_run
            * (1.0 + pressure * 0.30))
            .clamp(0.0, 1.0)
    }

    #[inline]
    pub fn appetite(
        urge: f32,
        selection: f32,
        boldness: f32,
        situational: f32,
        desire: f32,
        shot_history: f32,
    ) -> f32 {
        let discernment = (1.0 + (selection - 0.5) * 0.9).clamp(0.55, 1.45);
        urge.powf(discernment) * boldness * situational * desire * shot_history
    }

    #[inline]
    pub fn range_ease(distance: f32, better_placed: bool) -> f32 {
        if better_placed {
            return 0.0;
        }
        let speculative = ((distance - 88.0) / 212.0).clamp(0.0, 1.0);
        let box_relief = Self::BOX_RELIEF * if distance <= 184.0 { 1.0 } else { 0.0 };
        let speculative_ease = (speculative * Self::LONG_RANGE_RELIEF).max(box_relief);
        let close_ease =
            (1.0 - distance / Self::POINT_BLANK_SPAN).clamp(0.0, 1.0) * Self::CLOSE_RANGE_RELIEF;
        speculative_ease.max(close_ease)
    }

    #[inline]
    pub fn bar_shape(spread: f32, range_ease: f32) -> f32 {
        Self::RELIEF_REFERENCE_BASE + spread * 0.24 - range_ease
    }

    #[inline]
    pub fn bar_level(shot_bar_base: f32) -> f32 {
        shot_bar_base / Self::RELIEF_REFERENCE_BASE
    }

    #[inline]
    pub fn threshold_floor(shot_bar_base: f32, population: f32) -> f32 {
        Self::LONG_RANGE_FLOOR * Self::bar_level(shot_bar_base) * population
    }

    #[inline]
    pub fn threshold(spread: f32, range_ease: f32, shot_bar_base: f32, population: f32) -> f32 {
        let shape = Self::bar_shape(spread, range_ease);
        let level = Self::bar_level(shot_bar_base);
        (shape * level * population).max(Self::threshold_floor(shot_bar_base, population))
    }

    #[inline]
    pub fn outcome(
        appetite: f32,
        threshold: f32,
        better_placed: bool,
        release_eligible: bool,
    ) -> ShotRollOutcome {
        if appetite >= threshold {
            ShotRollOutcome::Shoot
        } else if better_placed || release_eligible {
            ShotRollOutcome::Pass
        } else {
            ShotRollOutcome::Hold
        }
    }

    pub fn evaluate(
        input: ShotDecisionInput,
        parameters: ShotDecisionParameters,
    ) -> ShotDecisionResult {
        let poise = Self::poise(input.stretched, input.physical_balance, input.first_time);
        let urge = Self::urge(
            input.distance,
            input.angle_clarity,
            input.angle_quality,
            input.corridor_clarity,
            input.reach,
            poise,
            input.sight_cover,
            input.pressure,
        );
        let situational = Self::situational_factor(
            input.match_time_ms,
            parameters.shot_settle_ms,
            input.opponent_recently_conceded,
            input.own_recently_conceded,
        );
        let desire = Self::desire(input.distance, input.striking_range, input.risk);
        let shot_history = Self::shot_history(input.shots_so_far);
        let appetite = Self::appetite(
            urge,
            input.selection,
            input.boldness,
            situational,
            desire,
            shot_history,
        );
        let range_ease = Self::range_ease(input.distance, input.better_placed);
        let threshold = Self::threshold(
            input.spread,
            range_ease,
            parameters.shot_bar_base,
            input.bar_population,
        );
        let outcome = Self::outcome(
            appetite,
            threshold,
            input.better_placed,
            input.release_eligible,
        );
        ShotDecisionResult {
            poise,
            urge,
            desire,
            situational,
            shot_history,
            appetite,
            range_ease,
            threshold,
            outcome,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{ShotDecisionMath, ShotRollOutcome};

    #[test]
    fn poise_matches_live_equation() {
        let actual = ShotDecisionMath::poise(0.4, 0.7, 0.2);
        let expected = ((1.0_f32 - 0.4_f32 * 0.45_f32)
            * (0.80_f32 + 0.7_f32 * 0.20_f32)
            * (1.0_f32 - 0.2_f32 * 0.8_f32))
            .clamp(0.0_f32, 1.0_f32);
        assert!((actual - expected).abs() < 1e-6);
    }

    #[test]
    fn settle_factor_matches_start_and_end_of_window() {
        assert!((ShotDecisionMath::situational_factor(0, 900_000, false, false) - 0.55).abs() < 1e-6);
        assert!((ShotDecisionMath::situational_factor(900_000, 900_000, false, false) - 1.0).abs() < 1e-6);
        assert!((ShotDecisionMath::situational_factor(0, 0, false, false) - 1.0).abs() < 1e-6);
    }

    #[test]
    fn threshold_is_monotone_in_shot_bar_base() {
        let low = ShotDecisionMath::threshold(0.5, 0.0, 0.76, 1.0);
        let baseline = ShotDecisionMath::threshold(0.5, 0.0, 0.82, 1.0);
        let high = ShotDecisionMath::threshold(0.5, 0.0, 0.90, 1.0);
        assert!(low < baseline && baseline < high);
    }

    #[test]
    fn outcome_preserves_shoot_pass_hold_order() {
        assert_eq!(ShotDecisionMath::outcome(0.9, 0.8, true, true), ShotRollOutcome::Shoot);
        assert_eq!(ShotDecisionMath::outcome(0.7, 0.8, true, false), ShotRollOutcome::Pass);
        assert_eq!(ShotDecisionMath::outcome(0.7, 0.8, false, true), ShotRollOutcome::Pass);
        assert_eq!(ShotDecisionMath::outcome(0.7, 0.8, false, false), ShotRollOutcome::Hold);
    }
}
