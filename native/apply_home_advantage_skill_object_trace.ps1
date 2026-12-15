$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$vendorRoot = Join-Path $repoRoot "vendor\open-football"
$expected = "3e0766d26cab3bf959e1e5d5b5c2307ba545ed14"
$actual = (& git -C $vendorRoot rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0 -or $actual -ne $expected) { throw "Unexpected Open Football submodule commit: $actual" }
$playerPath = Join-Path $vendorRoot "src\core\src\match\engine\player\player.rs"
$skillPath = Join-Path $vendorRoot "src\core\src\match\engine\player\strategies\shared\players\ops\skill\effective_skill.rs"
function Read-Normalized([string]$Path) {
    if (-not (Test-Path $Path)) { throw "Source file not found: $Path" }
    return [System.IO.File]::ReadAllText($Path).Replace([char]13+[char]10,[char]10)
}
function Replace-Once([string]$Path,[string]$Old,[string]$New,[string]$Marker) {
    $s = Read-Normalized $Path
    $Old = $Old.Replace([char]13+[char]10,[char]10)
    $New = $New.Replace([char]13+[char]10,[char]10)
    if ($s.Contains($Marker)) { return }
    if (-not $s.Contains($Old)) { throw "Patch anchor not found in $Path : $Marker" }
    [System.IO.File]::WriteAllText($Path,$s.Replace($Old,$New),[System.Text.UTF8Encoding]::new($false))
}

$oldRefresh = @'
    pub fn refresh_skill_reads(&mut self, minute: u32) {
        if self.skill_reads_at(minute).is_some() {
            return;
        }
        let bands = SkillBands::priced(self, minute);
        self.skill_reads = Some(SkillReads {
            key: SkillReadsKey::of(self, minute),
            bands,
            decision_quality: sc::decision_quality_with(self, &bands),
        });
    }
'@
$newRefresh = @'
    pub fn refresh_skill_reads(&mut self, minute: u32) {
        let previous_crowd = self.skill_reads
            .map(|reads| f32::from_bits(reads.key.crowd_arousal))
            .unwrap_or(f32::NAN);
        let current_crowd = self.crowd_arousal;
        let key_matches = self.skill_reads_at(minute).is_some();
        if key_matches { return; }
        static HOME_SKILL_REFRESH_DIAG: std::sync::atomic::AtomicU64 =
            std::sync::atomic::AtomicU64::new(0);
        let refresh_index = HOME_SKILL_REFRESH_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        if refresh_index < 1024 {
            println!("[FC_Sim][HomeAdvantageSkillRefresh] player_id={} team_id={} minute={} object_ptr={:#x} previous_crowd={:.5} current_crowd={:.5} crowd_changed={} cache_key_match_before=false",
                self.id, self.team_id, minute, self as *const MatchPlayer as usize,
                previous_crowd, current_crowd, previous_crowd.to_bits() != current_crowd.to_bits());
        }
        let bands = SkillBands::priced(self, minute);
        self.skill_reads = Some(SkillReads {
            key: SkillReadsKey::of(self, minute),
            bands,
            decision_quality: sc::decision_quality_with(self, &bands),
        });
        if refresh_index < 1024 {
            println!("[FC_Sim][HomeAdvantageSkillRefreshDone] player_id={} team_id={} minute={} object_ptr={:#x} cached_crowd={:.5} current_crowd={:.5} cache_key_match_after={}",
                self.id, self.team_id, minute, self as *const MatchPlayer as usize,
                bands.crowd, self.crowd_arousal, self.skill_reads_at(minute).is_some());
        }
    }
'@
Replace-Once $playerPath $oldRefresh $newRefresh "HomeAdvantageSkillRefresh"

$oldStruct = @'
pub struct SkillBands {
    recovered_technical: f32,
'@
$newStruct = @'
pub struct SkillBands {
    player_id: u32,
    player_object_ptr: usize,
    recovered_technical: f32,
'@
Replace-Once $skillPath $oldStruct $newStruct "player_object_ptr: usize"

$oldLiteral = @'
        SkillBands {
            recovered_technical: recover(SkillCategory::Technical),
'@
$newLiteral = @'
        SkillBands {
            player_id: player.id,
            player_object_ptr: player as *const MatchPlayer as usize,
            recovered_technical: recover(SkillCategory::Technical),
'@
Replace-Once $skillPath $oldLiteral $newLiteral "player_object_ptr: player as *const MatchPlayer"

$oldPriced = @'
            injury: player.injury_handicap(),
        }
    }

    /// Effective skill for the supplied base value in the given category.
'@
$newPriced = @'
            injury: player.injury_handicap(),
        };
        static HOME_SKILL_PRICED_DIAG: std::sync::atomic::AtomicU64 =
            std::sync::atomic::AtomicU64::new(0);
        let priced_index = HOME_SKILL_PRICED_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        if priced_index < 2048 {
            println!("[FC_Sim][HomeAdvantageSkillPriced] player_id={} team_id={} minute={} object_ptr={:#x} crowd={:.5} recovered_technical={:.5} recovered_mental={:.5} recovered_explosive={:.5}",
                bands.player_id, player.team_id, minute, bands.player_object_ptr, bands.crowd,
                bands.recovered_technical, bands.recovered_mental, bands.recovered_explosive);
        }
        bands
    }

    /// Effective skill for the supplied base value in the given category.
'@
Replace-Once $skillPath $oldPriced $newPriced "HomeAdvantageSkillPriced"

$oldBandsApply = @'
        (base
            * recovered
            * extra
            * self.crowd
            * self.settling
            * self.settledness
            * self.matchday_form
            * self.injury)
            .clamp(1.0, 20.0)
    }
}
'@
$newBandsApply = @'
        let effective = (base
            * recovered
            * extra
            * self.crowd
            * self.settling
            * self.settledness
            * self.matchday_form
            * self.injury)
            .clamp(1.0, 20.0);
        static HOME_SKILL_BANDS_APPLY_DIAG: std::sync::atomic::AtomicU64 =
            std::sync::atomic::AtomicU64::new(0);
        let apply_index = HOME_SKILL_BANDS_APPLY_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        if apply_index < 4096 {
            println!("[FC_Sim][HomeAdvantageSkillBandsApply] player_id={} object_ptr={:#x} category={:?} base={:.5} crowd={:.5} recovered={:.5} extra={:.5} settling={:.5} settledness={:.5} form={:.5} injury={:.5} effective={:.5}",
                self.player_id, self.player_object_ptr, category, base, self.crowd, recovered,
                extra, self.settling, self.settledness, self.matchday_form, self.injury, effective);
        }
        effective
    }
}
'@
Replace-Once $skillPath $oldBandsApply $newBandsApply "HomeAdvantageSkillBandsApply"

$oldEffective = @'
    pub fn apply(player: &MatchPlayer, base: f32, ctx: ActionContext) -> f32 {
        if let Some(bands) = player.current_skill_bands(ctx.minute) {
            let v = bands.apply(base, ctx.category);
            debug_assert_eq!(
                v.to_bits(),
                Self::direct(player, base, ctx).to_bits(),
                "skill-bands memo mismatch: player={}",
                player.id
            );
            return v;
        }
        Self::direct(player, base, ctx)
    }
'@
$newEffective = @'
    pub fn apply(player: &MatchPlayer, base: f32, ctx: ActionContext) -> f32 {
        let player_object_ptr = player as *const MatchPlayer as usize;
        if let Some(bands) = player.current_skill_bands(ctx.minute) {
            let v = bands.apply(base, ctx.category);
            static HOME_SKILL_EFFECTIVE_DIAG: std::sync::atomic::AtomicU64 =
                std::sync::atomic::AtomicU64::new(0);
            let index = HOME_SKILL_EFFECTIVE_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
            if index < 4096 {
                println!("[FC_Sim][HomeAdvantageSkillEffective] player_id={} team_id={} minute={} player_object_ptr={:#x} bands_object_ptr={:#x} cache_used=true live_crowd={:.5} applied_crowd={:.5} base={:.5} effective={:.5}",
                    player.id, player.team_id, ctx.minute, player_object_ptr,
                    bands.player_object_ptr, player.crowd_arousal, bands.crowd, base, v);
            }
            debug_assert_eq!(
                v.to_bits(),
                Self::direct(player, base, ctx).to_bits(),
                "skill-bands memo mismatch: player={}",
                player.id
            );
            return v;
        }
        let v = Self::direct(player, base, ctx);
        static HOME_SKILL_EFFECTIVE_DIRECT_DIAG: std::sync::atomic::AtomicU64 =
            std::sync::atomic::AtomicU64::new(0);
        let index = HOME_SKILL_EFFECTIVE_DIRECT_DIAG.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        if index < 4096 {
            println!("[FC_Sim][HomeAdvantageSkillEffective] player_id={} team_id={} minute={} player_object_ptr={:#x} cache_used=false live_crowd={:.5} applied_crowd={:.5} base={:.5} effective={:.5}",
                player.id, player.team_id, ctx.minute, player_object_ptr,
                player.crowd_arousal, player.crowd_arousal, base, v);
        }
        v
    }
'@
Replace-Once $skillPath $oldEffective $newEffective "HOME_SKILL_EFFECTIVE_DIRECT_DIAG"

Write-Host "[HomeAdvantageSkillTrace] Patched refresh_skill_reads, SkillBands::priced, EffectiveSkill::apply and SkillBands::apply."
Write-Host "[HomeAdvantageSkillTrace] Diagnostic-only; no player values, multipliers or decision thresholds changed."
