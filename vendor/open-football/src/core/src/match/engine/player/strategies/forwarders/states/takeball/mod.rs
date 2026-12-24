use crate::r#match::forwarders::states::ForwardState;
use crate::r#match::forwarders::states::shared::{
    ActivityIntensity, ForwardCondition, ForwardRead,
};
use crate::r#match::player::strategies::shared::states::{LooseBallChase, LooseBallSeparation};
use crate::r#match::{
    ConditionContext, StateChangeResult, StateProcessingContext, StateProcessingHandler,
};
use nalgebra::Vector3;
use std::sync::atomic::{AtomicUsize, Ordering};

// Bounded diagnostic-only trace: enough samples to distinguish a weak
// interception command from a velocity cancelled by separation, without
// flooding a full match log.
static LOW_SPEED_CHASE_TRACE_COUNT: AtomicUsize = AtomicUsize::new(0);

#[derive(Default, Clone)]
pub struct ForwardTakeBallState {}

impl StateProcessingHandler for ForwardTakeBallState {
    fn process(&self, ctx: &StateProcessingContext) -> Option<StateChangeResult> {
        // His and at his feet — TakeBall is the wrong state. Transition
        // to Running so the "has ball" paths can pick Shooting / Passing /
        // Dribbling. His but beyond his feet is still a chase: nothing
        // draws it to him (`Ball::move_to`), he has to get there.
        if ctx.ball().mine_to_play() {
            return Some(StateChangeResult::with_forward_state(ForwardState::Running));
        }
        // Somebody else has it: the read's.
        if ctx.ball().is_owned() && !ctx.player.has_ball(ctx) {
            return Some(ForwardRead::change(ctx));
        }

        // Ball is loose: commit. No distance cap, no teammate yield, no
        // "opponent is closer" bailout. The election committed this player;
        // second-guessing here created stalemates where two players each
        // deferred to the other and a stationary ball sat untouched.
        None
    }

    fn velocity(&self, ctx: &StateProcessingContext) -> Option<Vector3<f32>> {
        // For an in-flight pass, the ball has real velocity — Seek would
        // just chase the ball's current position and lag behind. Pursuit
        // predicts an interception point based on our speed and the ball's
        // velocity, which is what we want whether the ball is rolling flat,
        // arriving from a lofted pass, or stationary (Pursuit reduces to
        // Seek when target velocity is ~0).
        //
        // If the ball is aerial the stable target is the landing point —
        // Pursuit on a flying ball overshoots — and for ground balls it is
        // the ball itself, led by its velocity. Both the aim point and the
        // steering cross smoothly between the two as it rises. This used to
        // snap at `ball_pos.z > 2.3`, which inverted the chaser's velocity
        // every time a bouncing ball crossed that height — see
        // `LooseBallChase::aim` for the measurement.
        let (target, mut arrive_velocity) = LooseBallChase::aim(ctx);
        let base_velocity = arrive_velocity;
        let ball_position = ctx.tick_context.positions.ball.position;
        let ball_velocity = ctx.tick_context.positions.ball.velocity;
        let ball_distance = (ball_position - ctx.player.position).norm();
        let target_distance = (target - ctx.player.position).norm();

        // Add separation force to prevent player stacking, ramped down as
        // he closes on the ball. Shared with every other `TakeBall` state;
        // see `LooseBallChase::apply_separation`.
        const SEPARATION: LooseBallSeparation = LooseBallSeparation::new(0.5, 15.0);
        LooseBallChase::apply_separation(
            ctx,
            target,
            &mut arrive_velocity,
            SEPARATION,
            ctx.player.max_speed_with_condition_cached(),
        );

        let final_speed = arrive_velocity.norm();
        let base_speed = base_velocity.norm();
        let max_speed = ctx.player.max_speed_with_condition_cached();
        let toward_speed = (target - ctx.player.position)
            .try_normalize(1e-3)
            .map_or(0.0, |direction| base_velocity.dot(&direction));
        // Steering velocities are expressed per physics tick (10 ms).
        // 0.05 units/tick is 5 units/s: well below a normal chase pace.
        if ball_distance > 10.0 && (base_speed < 0.05 || final_speed < 0.05) {
            let sample = LOW_SPEED_CHASE_TRACE_COUNT.fetch_add(1, Ordering::Relaxed);
            if sample < 64 {
                eprintln!(
                    "[LooseBallChaseLowSpeedDiag] player_id={} owner_id={:?} player_pos={:?} player_velocity={:?} ball_pos={:?} ball_vel={:?} target={:?} ball_distance={:.3} target_distance={:.3} max_speed_units_per_s={:.3} base_velocity={:?} base_speed_units_per_s={:.3} base_toward_speed_units_per_s={:.3} final_velocity={:?} final_speed_units_per_s={:.3} separation_delta={:?} sample={}/64",
                    ctx.player.id,
                    ctx.ball().owner_id(),
                    ctx.player.position,
                    ctx.player.velocity,
                    ball_position,
                    ball_velocity,
                    target,
                    ball_distance,
                    target_distance,
                    max_speed * 100.0,
                    base_velocity,
                    base_speed * 100.0,
                    toward_speed * 100.0,
                    arrive_velocity,
                    final_speed * 100.0,
                    arrive_velocity - base_velocity,
                    sample + 1,
                );
            }
        }

        Some(arrive_velocity)
    }

    fn process_conditions(&self, ctx: ConditionContext) {
        // Taking ball is very high intensity - explosive action to claim possession
        ForwardCondition::new(ActivityIntensity::VeryHigh).process(ctx);
    }
}
