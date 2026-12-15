$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$vendor = Join-Path $repoRoot "vendor\open-football\src\core\src\match\engine"
$contextPath = Join-Path $vendor "flow\context\score_reaction.rs"
$shapePath = Join-Path $vendor "engine\tick\shape.rs"
$stancePath = Join-Path $vendor "teamplay\coach\stance.rs"
$refPath = Join-Path $vendor "officiating\referee.rs"
$lifePath = Join-Path $vendor "engine\run\lifecycle.rs"
$skillPath = Join-Path $repoRoot "vendor\open-football\src\core\src\match\engine\player\strategies\shared\players\ops\skill\effective_skill.rs"
$foulPath = Join-Path $vendor "player\events\players.rs"

function Read-Source([string]$Path) {
    if (-not (Test-Path $Path)) { throw "Open Football source file not found: $Path" }
    return [System.IO.File]::ReadAllText($Path)
}
function Replace-Once([string]$Path, [string]$Old, [string]$New, [string]$Marker) {
    # Normalize line endings before matching. Windows Git checkouts may use
    # CRLF while PowerShell here-strings use the script's newline style.
    $s = (Read-Source $Path) -replace "`r`n", "`n"
    $Old = $Old -replace "`r`n", "`n"
    $New = $New -replace "`r`n", "`n"
    if ($s.Contains($Marker)) { return }
    if (-not $s.Contains($Old)) {
        throw "Patch anchor not found after newline normalization in $Path : $Marker"
    }
    $s = $s.Replace($Old, $New)
    [System.IO.File]::WriteAllText($Path, $s, [System.Text.UTF8Encoding]::new($false))
}

$oldContext = @'
    pub fn home_flat() -> bool {
        use std::sync::OnceLock;
        static FLAT: OnceLock<bool> = OnceLock::new();
        *FLAT.get_or_init(|| var("OF_HOME_FLAT").is_ok())
    }
'@
$newContext = @'
    pub fn home_flat() -> bool {
        use std::sync::OnceLock;
        static FLAT: OnceLock<bool> = OnceLock::new();
        *FLAT.get_or_init(|| var("OF_HOME_FLAT").is_ok())
    }

    /// FC_Sim diagnostic-only decomposition switch. Defaults to false.
    pub fn home_tactics_flat() -> bool {
        use std::sync::OnceLock;
        static FLAT: OnceLock<bool> = OnceLock::new();
        *FLAT.get_or_init(|| var("OF_HOME_TACTICS_FLAT").is_ok())
    }

    /// FC_Sim diagnostic-only decomposition switch. Defaults to false.
    pub fn home_referee_flat() -> bool {
        use std::sync::OnceLock;
        static FLAT: OnceLock<bool> = OnceLock::new();
        *FLAT.get_or_init(|| var("OF_HOME_REFEREE_FLAT").is_ok())
    }
'@
Replace-Once $contextPath $oldContext $newContext "pub fn home_tactics_flat()"

$oldShape = 'home_edge: if MatchContext::home_flat() {'
$newShape = 'home_edge: if MatchContext::home_flat() || MatchContext::home_tactics_flat() {'
Replace-Once $shapePath $oldShape $newShape "MatchContext::home_tactics_flat()"

# The coach's opening outlook also reads the venue edge; keep it inside the
# tactical channel so the isolated tactical arm is complete.
$oldStance = 'let venue = if MatchContext::home_flat() {'
$newStance = 'let venue = if MatchContext::home_flat() || MatchContext::home_tactics_flat() {'
Replace-Once $stancePath $oldStance $newStance "MatchContext::home_tactics_flat()"

$oldRef = 'let crowd_pressure = if MatchContext::home_flat() {'
$newRef = 'let crowd_pressure = if MatchContext::home_flat() || MatchContext::home_referee_flat() {'
Replace-Once $refPath $oldRef $newRef "MatchContext::home_referee_flat()"

$oldLifeAssignment = @'
            p.crowd_arousal = if p.team_id == home_team_id {
                home_arousal
            } else {
                away_arousal
            };
'@
$newLifeAssignment = @'
            p.crowd_arousal = if p.team_id == home_team_id {
                home_arousal
            } else {
                away_arousal
            };
            // MatchContext owns a separate MatchPlayerCollection cloned
            // before MatchField is built. Skill decisions price that copy,
            // so keep the two match snapshots in sync at kickoff.
            context.players.update_player(p.id, p.clone());
'@
Replace-Once $lifePath $oldLifeAssignment $newLifeAssignment "context.players.update_player(p.id, p.clone())"

# Verify the write immediately, even when the update_player patch was already present.
$oldSyncProbe = '            context.players.update_player(p.id, p.clone());'
$newSyncProbe = @'
            context.players.update_player(p.id, p.clone());
            let synced_crowd = context.players.by_id(p.id)
                .map(|stored| stored.crowd_arousal)
                .unwrap_or(f32::NAN);
            println!("[FC_Sim][HomeAdvantageSkillSync] player_id={} field_crowd={:.5} context_crowd={:.5} match={}",
                p.id, p.crowd_arousal, synced_crowd,
                (p.crowd_arousal - synced_crowd).abs() < 0.000001);
'@
Replace-Once $lifePath $oldSyncProbe $newSyncProbe "HomeAdvantageSkillSync"

# The context-owned player collection must be mutable while the kickoff
# arousal stamp is copied into it.
$oldApplySignature = '    fn apply_home_advantage(field: &mut MatchField, context: &MatchContext) {'
$newApplySignature = '    fn apply_home_advantage(field: &mut MatchField, context: &mut MatchContext) {'
Replace-Once $lifePath $oldApplySignature $newApplySignature "fn apply_home_advantage(field: &mut MatchField, context: &mut MatchContext)"

$oldApplyCall = '        Self::apply_home_advantage(&mut field, &context);'
$newApplyCall = '        Self::apply_home_advantage(&mut field, &mut context);'
Replace-Once $lifePath $oldApplyCall $newApplyCall 'Self::apply_home_advantage(&mut field, &mut context)'



$oldTactical = @'
        TeamTacticalState::refresh(
            &mut context.tactical_home,
            &mut context.tactical_away,
            &inputs,
        );
'@
$newTactical = @'
        TeamTacticalState::refresh(
            &mut context.tactical_home,
            &mut context.tactical_away,
            &inputs,
        );
        static HOME_TACTICS_DIAG: std::sync::Once = std::sync::Once::new();
        HOME_TACTICS_DIAG.call_once(|| {
            println!("[FC_Sim][HomeAdvantageTacticsApplied] home_edge={:.5} home_press={:.5} home_risk={:.5} home_tempo={:.5} away_press={:.5} away_risk={:.5} away_tempo={:.5}",
                inputs.home_edge,
                context.tactical_home.press_intensity,
                context.tactical_home.risk_appetite,
                context.tactical_home.tempo,
                context.tactical_away.press_intensity,
                context.tactical_away.risk_appetite,
                context.tactical_away.tempo);
        });
'@
Replace-Once $shapePath $oldTactical $newTactical "HomeAdvantageTacticsApplied"

$oldSkill = @'
        (base
            * recovered
            * extra
            * self.crowd
            * self.settling
            * self.settledness
            * self.matchday_form
            * self.injury)
            .clamp(1.0, 20.0)
'@
$newSkill = @'
        let effective = (base
            * recovered
            * extra
            * self.crowd
            * self.settling
            * self.settledness
            * self.matchday_form
            * self.injury)
            .clamp(1.0, 20.0);
        static HOME_SKILL_EFFECTIVE_DIAG: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let diag_index = HOME_SKILL_EFFECTIVE_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        if diag_index < 2048 {
            println!("[FC_Sim][HomeAdvantageSkillEffective] category={:?} base={:.3} crowd={:.5} recovered={:.5} extra={:.5} settling={:.5} settledness={:.5} form={:.5} injury={:.5} effective={:.5}",
                category, base, self.crowd, recovered, extra, self.settling, self.settledness,
                self.matchday_form, self.injury, effective);
        }
        effective
'@
Replace-Once $skillPath $oldSkill $newSkill "HomeAdvantageSkillEffective"

# Observe the actual player value at the entry to every effective-skill read.
# This also captures the direct fallback when a pre-stamp memo is stale.
$oldApplySkill = @'
    pub fn apply(player: &MatchPlayer, base: f32, ctx: ActionContext) -> f32 {
        if let Some(bands) = player.current_skill_bands(ctx.minute) {
'@
$newApplySkill = @'
    pub fn apply(player: &MatchPlayer, base: f32, ctx: ActionContext) -> f32 {
        static HOME_SKILL_APPLY_DIAG: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let diag_index = HOME_SKILL_APPLY_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        if diag_index < 2048 {
            println!("[FC_Sim][HomeAdvantageSkillApply] player_id={} minute={} crowd={:.5} memo_current={}",
                player.id, ctx.minute, player.crowd_arousal,
                player.current_skill_bands(ctx.minute).is_some());
        }
        if let Some(bands) = player.current_skill_bands(ctx.minute) {
'@
Replace-Once $skillPath $oldApplySkill $newApplySkill "HomeAdvantageSkillApply"

$oldProbability = @'
        if ctx.deliberate {
            return (raw + 0.35).clamp(0.88, 0.99);
        }
        match ctx.location {
            // Normal-contact band lifted [0.10, 0.55] → [0.25, 0.75]
            // alongside the raw-base lift above.
            ContactLocation::Normal => raw.clamp(0.25, 0.75),
            ContactLocation::ClearFoul => raw.clamp(0.70, 0.96),
            // Box ceiling 0.90 → 0.50: real referees are demonstrably
            // more reluctant to whistle in the penalty area — the same
            // contact that draws a free kick at halfway is waved on in
            // the box unless it's clear. Counterweights the raw-base
            // lift so the penalty rate stays in the real ~0.27/match
            // band instead of scaling with the foul-count fix.
            ContactLocation::PenaltyBox => raw.clamp(0.12, 0.50),
        }
'@
$newProbability = @'
        let probability = if ctx.deliberate {
            (raw + 0.35).clamp(0.88, 0.99)
        } else {
            match ctx.location {
                // Normal-contact band lifted [0.10, 0.55] → [0.25, 0.75]
                // alongside the raw-base lift above.
                ContactLocation::Normal => raw.clamp(0.25, 0.75),
                ContactLocation::ClearFoul => raw.clamp(0.70, 0.96),
                // Box ceiling 0.90 → 0.50: real referees are demonstrably
                // more reluctant to whistle in the penalty area — the same
                // contact that draws a free kick at halfway is waved on in
                // the box unless it's clear. Counterweights the raw-base
                // lift so the penalty rate stays in the real ~0.27/match
                // band instead of scaling with the foul-count fix.
                ContactLocation::PenaltyBox => raw.clamp(0.12, 0.50),
            }
        };
        static HOME_REFEREE_DIAG: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let diag_index = HOME_REFEREE_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        if diag_index < 128 {
            println!("[FC_Sim][HomeAdvantageRefereeCall] fouled_team_is_home={} location={:?} home_bias={:.5} crowd_pressure={:.5} bias_term={:.6} probability={:.5}",
                ctx.fouled_team_is_home, ctx.location, self.home_bias, crowd_pressure, bias_term, probability);
        }
        probability
'@
Replace-Once $refPath $oldProbability $newProbability "HomeAdvantageRefereeCall"

Write-Host "[HomeAdvantageDiag] Independent skill/tactics/referee controls and channel traces are patched."

$oldFoulDecision = @'
        if context.rng.unit_f32() >= call_prob {
'@
$newFoulDecision = @'
        let call_roll = context.rng.unit_f32();
        let called = call_roll < call_prob;
        static HOME_FOUL_CALLS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        static AWAY_FOUL_CALLS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        static HOME_FOUL_WHISTLES: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        static AWAY_FOUL_WHISTLES: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let (attempts, whistles) = if call_ctx.fouled_team_is_home {
            (&HOME_FOUL_CALLS, &HOME_FOUL_WHISTLES)
        } else {
            (&AWAY_FOUL_CALLS, &AWAY_FOUL_WHISTLES)
        };
        let event_index = attempts.fetch_add(1, std::sync::atomic::Ordering::Relaxed) + 1;
        if called {
            whistles.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        }
        if event_index <= 256 {
            println!("[FC_Sim][HomeAdvantageRefereeOutcome] fouled_team_is_home={} event={} severity={:?} source={:?} location={:?} probability={:.5} roll={:.5} called={} home_calls={} home_whistles={} away_calls={} away_whistles={}",
                call_ctx.fouled_team_is_home, event_index, severity, source, call_ctx.location,
                call_prob, call_roll, called,
                HOME_FOUL_CALLS.load(std::sync::atomic::Ordering::Relaxed),
                HOME_FOUL_WHISTLES.load(std::sync::atomic::Ordering::Relaxed),
                AWAY_FOUL_CALLS.load(std::sync::atomic::Ordering::Relaxed),
                AWAY_FOUL_WHISTLES.load(std::sync::atomic::Ordering::Relaxed));
        }
        if !called {
'@
Replace-Once $foulPath $oldFoulDecision $newFoulDecision "HomeAdvantageRefereeOutcome"


# Trace the exact player snapshot consumed by SkillBands::priced. This is
# separate from the final multiplier trace above and includes player/team IDs.
$oldPriced = @'
        SkillBands {
            recovered_technical: recover(SkillCategory::Technical),
            recovered_mental: recover(SkillCategory::Mental),
            recovered_explosive: recover(SkillCategory::Explosive),
            extra_mental: EffectiveSkill::late_game_mental_extra(
                player,
                ActionContext {
                    minute,
                    category: SkillCategory::Mental,
                },
            ),
            crowd: player.crowd_arousal,
            settling: EntrySettling::factor(player, minute),
            settledness: player.settledness,
            matchday_form: player.matchday_form,
            injury: player.injury_handicap(),
        }
'@
$newPriced = @'
        let bands = SkillBands {
            recovered_technical: recover(SkillCategory::Technical),
            recovered_mental: recover(SkillCategory::Mental),
            recovered_explosive: recover(SkillCategory::Explosive),
            extra_mental: EffectiveSkill::late_game_mental_extra(
                player,
                ActionContext {
                    minute,
                    category: SkillCategory::Mental,
                },
            ),
            crowd: player.crowd_arousal,
            settling: EntrySettling::factor(player, minute),
            settledness: player.settledness,
            matchday_form: player.matchday_form,
            injury: player.injury_handicap(),
        };
        static HOME_SKILL_PRICED_DIAG: std::sync::atomic::AtomicU64 =
            std::sync::atomic::AtomicU64::new(0);
        let diag_index = HOME_SKILL_PRICED_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        if diag_index < 512 {
            println!("[FC_Sim][HomeAdvantageSkillPriced] player_id={} team_id={} minute={} crowd={:.5} recovered_technical={:.5} recovered_mental={:.5} recovered_explosive={:.5}",
                player.id, player.team_id, minute, bands.crowd,
                bands.recovered_technical, bands.recovered_mental, bands.recovered_explosive);
        }
        bands
'@
Replace-Once $skillPath $oldPriced $newPriced "HomeAdvantageSkillPriced"

Write-Host "[HomeAdvantageDiag] Actual referee whistle outcomes are instrumented."