//! **The penalty shootout** — a resumable kick-by-kick resolver.
//! The taker rotation, phase, pending pair and score are owned by Shootout,
//! so a live match session can yield between individual kicks.

use crate::r#match::engine::engine::*;
use crate::r#match::engine::set_pieces::SetPieces;
use std::cmp::Ordering;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum ShootoutPhase {
    BestOfFive,
    SuddenDeath,
    Finished,
}

/// One shootout in progress. No borrowed field is retained: the authoritative
/// field is supplied for each kick, allowing this value to live inside a
/// persistent LiveMatchSession without a self-referential borrow.
pub(crate) struct Shootout {
    home_id: u32,
    away_id: u32,
    home_takers: Vec<u32>,
    away_takers: Vec<u32>,
    home_keeper: Option<u32>,
    away_keeper: Option<u32>,
    home_idx: usize,
    away_idx: usize,
    home_score: u8,
    away_score: u8,
    phase: ShootoutPhase,
    best_round: u8,
    best_away_pending: bool,
    sudden_rounds: u8,
    sudden_home_taker: Option<u32>,
    sudden_away_taker: Option<u32>,
    sudden_away_pending: bool,
}

impl Shootout {
    pub(crate) fn new(field: &MatchField, home_id: u32, away_id: u32) -> Self {
        Self {
            home_id,
            away_id,
            home_takers: Self::takers_for(field, home_id),
            away_takers: Self::takers_for(field, away_id),
            home_keeper: Self::keeper_for(field, home_id),
            away_keeper: Self::keeper_for(field, away_id),
            home_idx: 0,
            away_idx: 0,
            home_score: 0,
            away_score: 0,
            phase: ShootoutPhase::BestOfFive,
            best_round: 0,
            best_away_pending: false,
            sudden_rounds: 0,
            sudden_home_taker: None,
            sudden_away_taker: None,
            sudden_away_pending: false,
        }
    }

    pub(crate) fn advance_one(&mut self, field: &MatchField, context: &mut MatchContext) -> bool {
        match self.phase {
            ShootoutPhase::Finished => true,
            ShootoutPhase::BestOfFive => self.advance_best_of_five(field, context),
            ShootoutPhase::SuddenDeath => self.advance_sudden_death(field, context),
        }
    }

    pub(crate) fn scores(&self) -> (u8, u8) {
        (self.home_score, self.away_score)
    }

    fn advance_best_of_five(&mut self, field: &MatchField, context: &mut MatchContext) -> bool {
        let round = self.best_round + 1;
        if !self.best_away_pending {
            if let Some(id) = self.next_home_taker() {
                let scored = context.rng.bernoulli(self.kick_prob(
                    field,
                    id,
                    self.away_keeper,
                    round,
                    false,
                ));
                self.record_kick(
                    context,
                    self.home_id,
                    id,
                    self.away_keeper,
                    round,
                    scored,
                    false,
                );
                if scored {
                    self.home_score += 1;
                }
            }

            let home_remaining_kicks = 5 - self.best_round;
            let away_remaining_kicks = 5 - self.best_round;
            if (self.home_score as i32 - self.away_score as i32).abs()
                > (home_remaining_kicks as i32 - 1).max(0) + away_remaining_kicks as i32
            {
                self.finish_best_phase();
                return self.phase == ShootoutPhase::Finished;
            }
            self.best_away_pending = true;
            return false;
        }

        if let Some(id) = self.next_away_taker() {
            let scored =
                context
                    .rng
                    .bernoulli(self.kick_prob(field, id, self.home_keeper, round, false));
            self.record_kick(
                context,
                self.away_id,
                id,
                self.home_keeper,
                round,
                scored,
                false,
            );
            if scored {
                self.away_score += 1;
            }
        }

        let home_remaining_kicks = 5 - self.best_round;
        let away_remaining_kicks = 5 - self.best_round;
        let cannot_catch = (self.home_score as i32 - self.away_score as i32).abs()
            > (home_remaining_kicks as i32 - 1).max(0) + (away_remaining_kicks as i32 - 1).max(0);
        self.best_away_pending = false;

        if cannot_catch {
            self.finish_best_phase();
        } else {
            self.best_round += 1;
            if self.best_round >= 5 {
                self.finish_best_phase();
            }
        }
        self.phase == ShootoutPhase::Finished
    }

    fn finish_best_phase(&mut self) {
        self.phase = if self.home_score == self.away_score {
            ShootoutPhase::SuddenDeath
        } else {
            ShootoutPhase::Finished
        };
    }

    fn advance_sudden_death(&mut self, field: &MatchField, context: &mut MatchContext) -> bool {
        if self.sudden_rounds >= 30 {
            self.phase = ShootoutPhase::Finished;
            return true;
        }

        if !self.sudden_away_pending {
            if self.sudden_home_taker.is_none() && self.sudden_away_taker.is_none() {
                self.sudden_home_taker = self.next_home_taker();
                self.sudden_away_taker = self.next_away_taker();
                if self.sudden_home_taker.is_none() || self.sudden_away_taker.is_none() {
                    self.phase = ShootoutPhase::Finished;
                    return true;
                }
            }

            let round = 5 + self.sudden_rounds + 1;
            let id = self.sudden_home_taker.expect("home taker prepared");
            let scored =
                context
                    .rng
                    .bernoulli(self.kick_prob(field, id, self.away_keeper, round, true));
            self.record_kick(
                context,
                self.home_id,
                id,
                self.away_keeper,
                round,
                scored,
                true,
            );
            if scored {
                self.home_score += 1;
            }
            self.sudden_away_pending = true;
            return false;
        }

        let round = 5 + self.sudden_rounds + 1;
        let id = self.sudden_away_taker.expect("away taker prepared");
        let scored =
            context
                .rng
                .bernoulli(self.kick_prob(field, id, self.home_keeper, round, true));
        self.record_kick(
            context,
            self.away_id,
            id,
            self.home_keeper,
            round,
            scored,
            true,
        );
        if scored {
            self.away_score += 1;
        }

        self.sudden_rounds += 1;
        self.sudden_home_taker = None;
        self.sudden_away_taker = None;
        self.sudden_away_pending = false;
        if self.home_score != self.away_score || self.sudden_rounds >= 30 {
            self.phase = ShootoutPhase::Finished;
        }
        self.phase == ShootoutPhase::Finished
    }

    fn takers_for(field: &MatchField, team_id: u32) -> Vec<u32> {
        let mut candidates: Vec<(u32, f32)> = field
            .players
            .iter()
            .filter(|p| p.team_id == team_id && !p.off_pitch)
            .filter(|p| {
                p.tactical_position.current_position.position_group()
                    != PlayerFieldPositionGroup::Goalkeeper
            })
            .map(|p| {
                let t = &p.skills.technical;
                let m = &p.skills.mental;
                let score = SetPieces::score_penalty_taker(
                    t.penalty_taking,
                    t.finishing,
                    m.composure,
                    p.attributes.pressure,
                    t.technique,
                    0.0,
                );
                (p.id, score)
            })
            .collect();
        candidates.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(Ordering::Equal));
        candidates.into_iter().take(11).map(|(id, _)| id).collect()
    }

    fn keeper_for(field: &MatchField, team_id: u32) -> Option<u32> {
        field
            .players
            .iter()
            .find(|p| {
                p.team_id == team_id
                    && !p.off_pitch
                    && p.tactical_position.current_position.position_group()
                        == PlayerFieldPositionGroup::Goalkeeper
            })
            .map(|p| p.id)
            .or_else(|| {
                field
                    .players
                    .iter()
                    .filter(|p| p.team_id == team_id && !p.off_pitch)
                    .max_by(|a, b| {
                        let sa = a.skills.goalkeeping.reflexes * 0.4
                            + a.skills.goalkeeping.handling * 0.3
                            + a.skills.goalkeeping.one_on_ones * 0.3;
                        let sb = b.skills.goalkeeping.reflexes * 0.4
                            + b.skills.goalkeeping.handling * 0.3
                            + b.skills.goalkeeping.one_on_ones * 0.3;
                        sa.partial_cmp(&sb).unwrap_or(Ordering::Equal)
                    })
                    .map(|p| p.id)
            })
    }

    fn taker_score_of(field: &MatchField, id: u32) -> f32 {
        field
            .players
            .iter()
            .find(|p| p.id == id)
            .map(|p| {
                let t = &p.skills.technical;
                let m = &p.skills.mental;
                SetPieces::score_penalty_taker(
                    t.penalty_taking,
                    t.finishing,
                    m.composure,
                    p.attributes.pressure,
                    t.technique,
                    0.0,
                )
                .clamp(0.05, 1.0)
            })
            .unwrap_or(0.5)
    }

    fn keeper_score_of(field: &MatchField, id: Option<u32>) -> f32 {
        match id {
            Some(id) => field
                .players
                .iter()
                .find(|p| p.id == id)
                .map(|p| {
                    let g = &p.skills.goalkeeping;
                    let m = &p.skills.mental;
                    SetPieces::score_keeper_save(
                        g.reflexes,
                        p.skills.physical.agility,
                        g.handling,
                        m.anticipation,
                        p.attributes.pressure,
                        m.concentration,
                    )
                    .clamp(0.05, 1.0)
                })
                .unwrap_or(0.5),
            None => 0.05,
        }
    }

    fn round_pressure(round_idx: u8, sudden_death: bool) -> f32 {
        if sudden_death {
            0.65
        } else {
            round_idx as f32 * 0.04
        }
    }

    fn kick_prob(
        &self,
        field: &MatchField,
        taker_id: u32,
        gk_id: Option<u32>,
        round_idx: u8,
        sudden_death: bool,
    ) -> f32 {
        let taker = Self::taker_score_of(field, taker_id);
        let keeper = Self::keeper_score_of(field, gk_id);
        let pressure = (0.35 + Self::round_pressure(round_idx, sudden_death)).clamp(0.0, 1.0);
        SetPieces::penalty_conversion_prob(taker, keeper, pressure, true)
    }

    fn next_home_taker(&mut self) -> Option<u32> {
        if self.home_takers.is_empty() {
            return None;
        }
        let id = self.home_takers[self.home_idx % self.home_takers.len()];
        self.home_idx += 1;
        Some(id)
    }

    fn next_away_taker(&mut self) -> Option<u32> {
        if self.away_takers.is_empty() {
            return None;
        }
        let id = self.away_takers[self.away_idx % self.away_takers.len()];
        self.away_idx += 1;
        Some(id)
    }

    fn record_kick(
        &self,
        context: &mut MatchContext,
        team_id: u32,
        taker_id: u32,
        goalkeeper_id: Option<u32>,
        round: u8,
        scored: bool,
        sudden_death: bool,
    ) {
        context.penalty_shootout_kicks.push(PenaltyShootoutKick {
            team_id,
            taker_id,
            goalkeeper_id,
            round,
            scored,
            sudden_death,
        });
    }
}
