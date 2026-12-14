$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$corePath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/attacking/forward_shot_decision.rs"
$takeBallPath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/goalkeepers/states/takeball/mod.rs"

if (-not (Test-Path $corePath)) { throw "Open Football source not found: $corePath. Run git submodule update --init --recursive." }
if (-not (Test-Path $takeBallPath)) { throw "Open Football goalkeeper source not found: $takeBallPath." }

function Replace-Once([string]$Text, [string]$Old, [string]$New, [string]$Marker, [string]$Label) {
    if ($Text.Contains($Marker)) { return $Text }
    $count = [regex]::Matches($Text, [regex]::Escape($Old)).Count
    if ($count -ne 1) { throw "$Label patch anchor count was $count; expected exactly 1. Source revision may have changed." }
    return $Text.Replace($Old, $New)
}

$core = [System.IO.File]::ReadAllText($corePath).Replace("`r`n", "`n")
$core = Replace-Once $core `
'    use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};' `
'    use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};
    use std::sync::Mutex;' `
'use std::sync::Mutex;' "Add mutex import"

$oldChase = @'
    pub struct KeeperChaseDiag;

    impl KeeperChaseDiag {
        /// One exit from `TakeBall`, by reason, and whether it happened on
        /// the tick he arrived.
        pub fn note_exit(reason: usize, first_tick: bool) {
            if first_tick {
                GK_CHASE_EXIT[0].fetch_add(1, Ordering::Relaxed);
                if reason < GK_CHASE_EXIT.len() {
                    GK_CHASE_EXIT[reason].fetch_add(1, Ordering::Relaxed);
                }
            } else {
                GK_CHASE_EXIT[7].fetch_add(1, Ordering::Relaxed);
            }
        }

        pub fn snapshot() -> [u64; 8] {
            let mut out = [0u64; 8];
            for (slot, c) in out.iter_mut().zip(GK_CHASE_EXIT.iter()) {
                *slot = c.load(Ordering::Relaxed);
            }
            out
        }
    }
'@
$newChase = @'
    pub struct KeeperChaseDiag;

    pub static GK_CHASE_TARGET_TRACE: Mutex<Vec<String>> = Mutex::new(Vec::new());

    impl KeeperChaseDiag {
        /// Count every exit by reason; separately retain the first-tick and
        /// later-exit totals. The old counter only recorded reasons on the
        /// first tick, leaving ordinary exits unclassified.
        pub fn note_exit(reason: usize, first_tick: bool) {
            if first_tick {
                GK_CHASE_EXIT[0].fetch_add(1, Ordering::Relaxed);
            } else {
                GK_CHASE_EXIT[7].fetch_add(1, Ordering::Relaxed);
            }
            if (1..=6).contains(&reason) {
                GK_CHASE_EXIT[reason].fetch_add(1, Ordering::Relaxed);
            }
        }

        pub fn snapshot() -> [u64; 8] {
            let mut out = [0u64; 8];
            for (slot, c) in out.iter_mut().zip(GK_CHASE_EXIT.iter()) {
                *slot = c.load(Ordering::Relaxed);
            }
            out
        }

        pub fn clear_target_trace() {
            if let Ok(mut trace) = GK_CHASE_TARGET_TRACE.lock() {
                trace.clear();
            }
        }

        pub fn note_target_trace(line: String) {
            if let Ok(mut trace) = GK_CHASE_TARGET_TRACE.lock() {
                if trace.len() < 256 {
                    trace.push(line);
                }
            }
        }

        pub fn target_trace_snapshot() -> Vec<String> {
            GK_CHASE_TARGET_TRACE
                .lock()
                .map(|trace| trace.clone())
                .unwrap_or_default()
        }
    }
'@
$core = Replace-Once $core $oldChase $newChase "pub static GK_CHASE_TARGET_TRACE" "Keeper chase diagnostic"

$takeBall = [System.IO.File]::ReadAllText($takeBallPath).Replace("`r`n", "`n")
$oldTarget = @'
        let target = LooseBallChase::meeting_point(
            ctx,
            ctx.tick_context.positions.ball.position,
            ctx.tick_context.positions.ball.velocity,
        );
        let target = if ctx.tick_context.ball.restart_taker == Some(ctx.player.id) {
            target
        } else {
            KeeperSweepLimit::contain(ctx, target, &GoalkeeperSkillProfile::from_ctx(ctx))
        };
'@
$newTarget = @'
        let raw_target = LooseBallChase::meeting_point(
            ctx,
            ctx.tick_context.positions.ball.position,
            ctx.tick_context.positions.ball.velocity,
        );
        let is_restart_taker = ctx.tick_context.ball.restart_taker == Some(ctx.player.id);
        let target = if is_restart_taker {
            raw_target
        } else {
            KeeperSweepLimit::contain(ctx, raw_target, &GoalkeeperSkillProfile::from_ctx(ctx))
        };

        #[cfg(feature = "match-logs")]
        if ctx.in_state_time == 0 || ctx.in_state_time % 20 == 0 {
            KeeperChaseDiag::note_target_trace(format!(
                "t={}ms player={} age_ticks={} restart_taker={} restart_set={} restart_mark={:?} raw_target=({:.2},{:.2},{:.2}) contained_target=({:.2},{:.2},{:.2}) keeper=({:.2},{:.2},{:.2}) ball=({:.2},{:.2},{:.2}) ball_velocity=({:.2},{:.2},{:.2}) ball_distance={:.2} pass_target={:?}",
                ctx.context.total_match_time,
                ctx.player.id,
                ctx.in_state_time,
                is_restart_taker,
                ctx.tick_context.ball.restart_set,
                ctx.tick_context.ball.restart_mark,
                raw_target.x, raw_target.y, raw_target.z,
                target.x, target.y, target.z,
                ctx.player.position.x, ctx.player.position.y, ctx.player.position.z,
                ctx.tick_context.positions.ball.position.x,
                ctx.tick_context.positions.ball.position.y,
                ctx.tick_context.positions.ball.position.z,
                ctx.tick_context.positions.ball.velocity.x,
                ctx.tick_context.positions.ball.velocity.y,
                ctx.tick_context.positions.ball.velocity.z,
                ctx.ball().distance(),
                ctx.tick_context.ball.pass_target
            ));
        }
'@
$takeBall = Replace-Once $takeBall $oldTarget $newTarget "raw_target=LooseBallChase" "Goalkeeper target trace"

[System.IO.File]::WriteAllText($corePath, $core, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText($takeBallPath, $takeBall, [System.Text.UTF8Encoding]::new($false))
Write-Host "[FC_Sim] Open Football goalkeeper diagnostics patch applied."
