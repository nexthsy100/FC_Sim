//! **The referee stops play for an injured player.**
//!
//! A knock is played on — the player gets up by himself. Anything worse
//! stops play and, if the ball was live, awards an immediate drop ball at the
//! stopped location. Treatment is handled by the injury and substitution
//! systems; it does not add a timed pause to the match restart.

use crate::r#match::engine::player::injury::InjuryGrade;
use crate::r#match::{MatchContext, MatchField, PlayerSide};
use nalgebra::Vector3;

pub struct InjuryStoppage;

impl InjuryStoppage {
    pub fn call(field: &mut MatchField, context: &mut MatchContext, severity: InjuryGrade) {
        if severity == InjuryGrade::Knock {
            return;
        }
        let now = context.current_tick();
        if field.ball.awaiting_restart.is_some() {
            // An existing restart is already placed. An injury may update the
            // injury ledger, but it must not add a treatment-time hold.
            return;
        }
        // A goal is its own stoppage; the celebration window covers it.
        if field.ball.in_net.is_some() {
            return;
        }
        let Some(taker) = Self::drop_ball_taker(field, context) else {
            return;
        };
        field.ball.stop_for_drop_ball(taker, now);
    }

    /// Law 8: dropped to the defending goalkeeper when play stopped inside
    /// his penalty area, otherwise to the nearest fit player of the side
    /// that last touched the ball. A keeper who is the one down injured is
    /// not given it: his nearest fit team-mate takes it for him.
    fn drop_ball_taker(field: &MatchField, context: &MatchContext) -> Option<u32> {
        let spot = field.ball.position;
        for side in [PlayerSide::Left, PlayerSide::Right] {
            if context
                .penalty_area(side == PlayerSide::Left)
                .contains(&spot)
            {
                let keeper = field.players.iter().find(|p| {
                    p.side == Some(side)
                        && !p.off_pitch
                        && p.tactical_position.current_position.is_goalkeeper()
                });
                if let Some(keeper) = keeper {
                    return if keeper.injury.is_none() {
                        Some(keeper.id)
                    } else {
                        Self::nearest_fit(field, keeper.team_id, spot)
                    };
                }
            }
        }
        let team = field
            .ball
            .current_owner
            .and_then(|id| field.get_player(id))
            .map(|p| p.team_id)
            .or(field.ball.last_touch_team_id)?;
        Self::nearest_fit(field, team, spot)
    }

    fn nearest_fit(field: &MatchField, team: u32, spot: Vector3<f32>) -> Option<u32> {
        field
            .players
            .iter()
            .filter(|p| p.team_id == team && !p.off_pitch && p.injury.is_none())
            .min_by(|a, b| {
                let da = (a.position - spot).magnitude_squared();
                let db = (b.position - spot).magnitude_squared();
                da.total_cmp(&db)
            })
            .map(|p| p.id)
    }
}
