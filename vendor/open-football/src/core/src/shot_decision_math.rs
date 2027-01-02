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
    pub first_time_cost: f32,
    pub stretch_cost: f32,
    pub box_relief: f32,
    pub close_range_relief: f32,
    pub long_range_relief: f32,
    pub long_range_floor: f32,
    pub history_start_shots: u32,
    pub history_step_penalty: f32,
    pub history_floor: f32,
}

impl Default for ShotDecisionParameters {
    fn default() -> Self {
        Self {
            shot_bar_base: 0.650,
            shot_settle_ms: 900_000,
            first_time_cost: 0.800,
            stretch_cost: 0.350,
            box_relief: 0.260,
            close_range_relief: 0.450,
            long_range_relief: 0.140,
            long_range_floor: 0.200,
            history_start_shots: 14,
            history_step_penalty: 0.040,
            history_floor: 0.350,
        }
    }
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
    const THROUGH_ON_GOAL_LIFT: f32 = 0.45;
    const TARGET_SIZE_WEIGHT: f32 = 0.33;
    const CORRIDOR_FLOOR_FAR: f32 = 0.15;
    const CORRIDOR_FLOOR_NEAR: f32 = 0.85;
    const CORRIDOR_FLOOR_SPAN: f32 = 176.0;
    const DESIRE_NEAR: f32 = 0.08;
    const DESIRE_FAR: f32 = 0.70;
    const POINT_BLANK_SPAN: f32 = 100.0;
    /// Gives hesitant opportunities a stronger response while preserving the
    /// fixed, player-independent shot threshold and player ranking.
    pub const URGE_RESPONSE_EXPONENT: f32 = 0.70;
    /// Calibrates the configured 0.855 shot-bar setting to a 0.65 multiplier.
    /// The prior 0.855 / 0.520 mapping inflated the threshold to 1.644x and
    /// suppressed shots across the live 10-fixture sample.
    pub const SHOT_BAR_LEVEL_SCALE: f32 = 0.76;

    #[inline]
    pub fn poise(stretched: f32, physical_balance: f32, first_time: f32) -> f32 {
        Self::poise_with_parameters(stretched, physical_balance, first_time, ShotDecisionParameters::default())
    }

    #[inline]
    pub fn poise_with_parameters(
        stretched: f32, physical_balance: f32, first_time: f32,
        parameters: ShotDecisionParameters,
    ) -> f32 {
        ((1.0 - stretched * parameters.stretch_cost)
            * (0.80 + physical_balance * 0.20)
            * (1.0 - first_time * parameters.first_time_cost))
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
        Self::shot_history_with_parameters(shots_so_far, ShotDecisionParameters::default())
    }

    #[inline]
    pub fn shot_history_with_parameters(shots_so_far: u32, parameters: ShotDecisionParameters) -> f32 {
        if shots_so_far > parameters.history_start_shots {
            (1.0 - (shots_so_far - parameters.history_start_shots) as f32
                * parameters.history_step_penalty).clamp(parameters.history_floor, 1.0)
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
        urge.powf(discernment * Self::URGE_RESPONSE_EXPONENT)
            * boldness * situational * desire * shot_history
    }

    #[inline]
    pub fn range_ease(distance: f32, better_placed: bool) -> f32 {
        Self::range_ease_with_parameters(distance, better_placed, ShotDecisionParameters::default())
    }

    #[inline]
    pub fn range_ease_with_parameters(
        distance: f32, better_placed: bool, parameters: ShotDecisionParameters,
    ) -> f32 {
        if better_placed {
            return 0.0;
        }
        let speculative = ((distance - 88.0) / 212.0).clamp(0.0, 1.0);
        let box_relief = parameters.box_relief * if distance <= 184.0 { 1.0 } else { 0.0 };
        let speculative_ease = (speculative * parameters.long_range_relief).max(box_relief);
        let close_ease =
            (1.0 - distance / Self::POINT_BLANK_SPAN).clamp(0.0, 1.0) * parameters.close_range_relief;
        speculative_ease.max(close_ease)
    }

    #[inline]
    pub fn bar_shape(spread: f32, range_ease: f32) -> f32 {
        Self::RELIEF_REFERENCE_BASE + spread * 0.24 - range_ease
    }

    #[inline]
    pub fn bar_level(shot_bar_base: f32) -> f32 {
        shot_bar_base * Self::SHOT_BAR_LEVEL_SCALE
    }

    #[inline]
    pub fn threshold_floor(shot_bar_base: f32, population: f32) -> f32 {
        Self::threshold_floor_with_parameters(shot_bar_base, population, ShotDecisionParameters::default())
    }

    #[inline]
    pub fn threshold_floor_with_parameters(
        shot_bar_base: f32, population: f32, parameters: ShotDecisionParameters,
    ) -> f32 {
        parameters.long_range_floor * Self::bar_level(shot_bar_base) * population
    }

    #[inline]
    pub fn threshold(spread: f32, range_ease: f32, shot_bar_base: f32, population: f32) -> f32 {
        Self::threshold_with_parameters(spread, range_ease, population, ShotDecisionParameters {
            shot_bar_base, ..ShotDecisionParameters::default()
        })
    }

    #[inline]
    pub fn threshold_with_parameters(
        spread: f32, range_ease: f32, population: f32, parameters: ShotDecisionParameters,
    ) -> f32 {
        let shape = Self::bar_shape(spread, range_ease);
        let level = Self::bar_level(parameters.shot_bar_base);
        (shape * level * population).max(
            Self::threshold_floor_with_parameters(parameters.shot_bar_base, population, parameters)
        )
    }

    /// Mirrors the live adapter's "genuinely better placed" outlet test.
    /// Distances are measured from the same opponent goal in engine units.
    #[inline]
    pub fn better_placed_outlet(
        carrier_goal_distance: f32,
        outlet_goal_distance: Option<f32>,
        decisions: f32,
        outlet_unmarked: bool,
    ) -> bool {
        let Some(outlet_distance) = outlet_goal_distance else { return false; };
        let generosity = (0.78 + decisions * 0.14).clamp(0.78, 0.92);
        outlet_unmarked
            && outlet_distance < carrier_goal_distance * generosity
            && outlet_distance < carrier_goal_distance - 96.0
    }

    /// Mirrors the live adapter's pressured release gate. A release is never
    /// backwards and is forbidden inside the penalty area (132 engine units).
    #[inline]
    pub fn release_is_eligible(
        distance: f32,
        comfortable: f32,
        outlet_goal_distance: Option<f32>,
        immediate_pressure: bool,
    ) -> bool {
        let Some(outlet_distance) = outlet_goal_distance else { return false; };
        distance > 132.0
            && distance <= comfortable
            && outlet_distance <= distance
            && immediate_pressure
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
        let poise = Self::poise_with_parameters(
            input.stretched, input.physical_balance, input.first_time, parameters,
        );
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
        let shot_history = Self::shot_history_with_parameters(input.shots_so_far, parameters);
        let appetite = Self::appetite(
            urge,
            input.selection,
            input.boldness,
            situational,
            desire,
            shot_history,
        );
        let range_ease = Self::range_ease_with_parameters(input.distance, input.better_placed, parameters);
        let threshold = Self::threshold_with_parameters(
            input.spread, range_ease, input.bar_population, parameters,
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
        let expected = ((1.0_f32 - 0.4_f32 * 0.35_f32)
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
        let baseline = ShotDecisionMath::threshold(0.5, 0.0, 0.855, 1.0);
        let high = ShotDecisionMath::threshold(0.5, 0.0, 0.90, 1.0);
        assert!(low < baseline && baseline < high);
    }

    #[test]
    fn tunable_parameters_change_only_their_shared_formula_terms() {
        let defaults = super::ShotDecisionParameters::default();
        let mut candidate = defaults;
        candidate.first_time_cost = 0.60;
        candidate.stretch_cost = 0.30;
        candidate.box_relief = 0.30;
        candidate.close_range_relief = 0.55;
        candidate.long_range_relief = 0.18;
        candidate.long_range_floor = 0.15;
        candidate.history_start_shots = 16;
        candidate.history_step_penalty = 0.03;
        candidate.history_floor = 0.45;

        assert_eq!(
            ShotDecisionMath::poise(0.5, 0.8, 0.5),
            ShotDecisionMath::poise_with_parameters(0.5, 0.8, 0.5, defaults)
        );
        assert!(
            ShotDecisionMath::poise_with_parameters(0.5, 0.8, 0.5, candidate)
                > ShotDecisionMath::poise_with_parameters(0.5, 0.8, 0.5, defaults)
        );
        assert!(
            ShotDecisionMath::range_ease_with_parameters(160.0, false, candidate)
                > ShotDecisionMath::range_ease_with_parameters(160.0, false, defaults)
        );
        assert_eq!(ShotDecisionMath::shot_history_with_parameters(16, candidate), 1.0);
        assert!(
            ShotDecisionMath::shot_history_with_parameters(17, candidate)
                > ShotDecisionMath::shot_history_with_parameters(17, defaults)
        );
        assert!(
            ShotDecisionMath::threshold_floor_with_parameters(0.82, 1.0, candidate)
                < ShotDecisionMath::threshold_floor_with_parameters(0.82, 1.0, defaults)
        );
    }

    #[test]
    fn live_pass_gates_match_strict_better_placed_and_release_boundaries() {
        assert!(ShotDecisionMath::better_placed_outlet(240.0, Some(120.0), 0.5, true));
        assert!(!ShotDecisionMath::better_placed_outlet(240.0, Some(144.0), 0.5, true),
            "the strict 12m margin excludes equality");
        assert!(!ShotDecisionMath::better_placed_outlet(240.0, Some(204.0), 0.5, true),
            "the strict Decisions-based ratio excludes equality");
        assert!(!ShotDecisionMath::better_placed_outlet(240.0, Some(145.0), 0.5, true),
            "a target less than 12m closer is not materially better placed");
        assert!(!ShotDecisionMath::better_placed_outlet(240.0, Some(120.0), 0.5, false),
            "a marked outlet is not a better-placed pass");
        assert!(!ShotDecisionMath::better_placed_outlet(240.0, None, 0.5, true));
        assert!(ShotDecisionMath::release_is_eligible(150.0, 160.0, Some(150.0), true),
            "a level outlet is eligible; backwards is not");
        assert!(ShotDecisionMath::release_is_eligible(150.0, 150.0, Some(149.0), true),
            "the comfortable-range boundary is inclusive");
        assert!(!ShotDecisionMath::release_is_eligible(132.0, 160.0, Some(120.0), true));
        assert!(!ShotDecisionMath::release_is_eligible(150.0, 149.0, Some(120.0), true));
        assert!(!ShotDecisionMath::release_is_eligible(150.0, 160.0, Some(151.0), true),
            "a backwards outlet cannot receive a release");
        assert!(!ShotDecisionMath::release_is_eligible(150.0, 160.0, Some(120.0), false));
        assert!(!ShotDecisionMath::release_is_eligible(150.0, 160.0, None, true));
    }

    #[test]
    fn outcome_preserves_shoot_pass_hold_order() {
        assert_eq!(ShotDecisionMath::outcome(0.9, 0.8, true, true), ShotRollOutcome::Shoot);
        assert_eq!(ShotDecisionMath::outcome(0.7, 0.8, true, false), ShotRollOutcome::Pass);
        assert_eq!(ShotDecisionMath::outcome(0.7, 0.8, false, true), ShotRollOutcome::Pass);
        assert_eq!(ShotDecisionMath::outcome(0.7, 0.8, false, false), ShotRollOutcome::Hold);
    }
}


#[cfg(test)]
mod fc_sim_shot_volume_calibration_tests {
    use super::{ShotDecisionMath, ShotDecisionParameters};

    #[test]
    fn fc_sim_shot_bar_default_matches_game_settings_and_preserves_quality_factors() {
        let parameters = ShotDecisionParameters::default();
        assert!((parameters.shot_bar_base - 0.650).abs() < 0.0001);
        assert!((parameters.long_range_relief - 0.140).abs() < 0.0001);
        assert!((ShotDecisionMath::TARGET_SIZE_WEIGHT - 0.33).abs() < 0.0001);
        assert!((ShotDecisionMath::CORRIDOR_FLOOR_FAR - 0.15).abs() < 0.0001);
    }

    #[test]
    fn fc_sim_configured_epl_shot_bar_maps_to_calibrated_threshold_level() {
        let level = ShotDecisionMath::bar_level(0.855);
        assert!((level - 0.6498).abs() < 0.0001,
            "the configured 0.855 bar must map to the replay-calibrated 0.65 level");
    }

    #[test]
    fn fc_sim_urge_response_boosts_low_appetite_more_than_high_appetite() {
        let low = ShotDecisionMath::appetite(0.30, 0.5, 1.0, 1.0, 1.0, 1.0);
        let medium = ShotDecisionMath::appetite(0.60, 0.5, 1.0, 1.0, 1.0, 1.0);
        let high = ShotDecisionMath::appetite(0.90, 0.5, 1.0, 1.0, 1.0, 1.0);

        assert!(low > 0.30 && medium > 0.60 && high > 0.90);
        assert!(low < medium && medium < high);
        let low_lift = low / 0.30;
        let high_lift = high / 0.90;
        assert!(low_lift > high_lift,
            "the change should help hesitant opportunities more than already-clear chances");
        assert!(low_lift < 1.45,
            "the response must remain bounded for very low-urge opportunities");
        assert!(high_lift < 1.04,
            "strong chances should receive only a small adjustment");
    }

    #[test]
    fn fc_sim_shot_bar_reduction_lowers_threshold_monotonically() {
        let current = ShotDecisionParameters::default();
        let previous = ShotDecisionParameters {
            shot_bar_base: 0.855,
            ..current
        };
        let previous_threshold =
            ShotDecisionMath::threshold_with_parameters(0.50, 0.12, 1.0, previous);
        let current_threshold =
            ShotDecisionMath::threshold_with_parameters(0.50, 0.12, 1.0, current);
        assert!(current_threshold < previous_threshold);
    }
}
