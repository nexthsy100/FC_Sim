$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$libPath = Join-Path $repoRoot "native\src\lib.rs"
$logDir = Join-Path $repoRoot "Log"
$logPath = Join-Path $logDir "player_mapping_715_test.txt"
$marker = "mod fc_sim_full_player_mapping_audit"

if (-not (Test-Path $libPath)) {
    throw "Rust source not found: $libPath"
}
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

$source = [System.IO.File]::ReadAllText($libPath)
if (-not $source.Contains($marker)) {
    $rustModule = @'

// Local full-database regression audit. This deliberately calls the production
// build_fm_skills() function rather than maintaining a second mapping implementation.
#[cfg(test)]
mod fc_sim_full_player_mapping_audit {
    use super::*;

    fn assert_player_skill(
        player: &serde_json::Value,
        player_id: &str,
        actual: f32,
        group: &str,
        key: &str,
        checked: &mut usize,
    ) {
        let expected = fm_skill_from_group(player, group, key);
        let error = (actual - expected).abs();
        assert!(
            error <= 0.0001,
            "PLAYER_SKILL_MAPPING_MISMATCH player_id={} group={} key={} actual={:.6} expected={:.6} error={:.6}",
            player_id, group, key, actual, expected, error
        );
        *checked += 1;
    }

    #[test]
    fn all_715_runtime_players_match_production_open_football_skill_mapping() {
        let document: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime_players.json must parse");
        let players = document["players"]
            .as_array()
            .expect("runtime_players.json must contain players array");

        assert_eq!(
            players.len(),
            715,
            "runtime player count changed; update this assertion intentionally"
        );

        let defaults = PlayerSkills::default();
        let mut total_fields_checked = 0usize;
        let mut goalkeeper_players = 0usize;
        let mut field_players = 0usize;

        for player in players {
            validate_fm_source_attributes(player)
                .unwrap_or_else(|error| panic!("SOURCE_ATTRIBUTE_INVALID: {error}"));

            let player_id = player
                .get("player_id")
                .and_then(|v| v.as_str())
                .unwrap_or("UNKNOWN");
            let name = player
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("UNKNOWN");
            let position = player
                .get("position")
                .and_then(|v| v.as_str())
                .unwrap_or("UNKNOWN");

            // This is the exact production mapping function used to build match players.
            let mapped = build_fm_skills(player);
            let mut checked = 0usize;

            macro_rules! check {
                ($actual:expr, $group:expr, $key:expr) => {
                    assert_player_skill(
                        player,
                        player_id,
                        $actual,
                        $group,
                        $key,
                        &mut checked,
                    );
                };
            }

            // Technical: 14 fields.
            check!(mapped.technical.corners, "technical", "corners");
            check!(mapped.technical.crossing, "technical", "crossing");
            check!(mapped.technical.dribbling, "technical", "dribbling");
            check!(mapped.technical.finishing, "technical", "finishing");
            check!(mapped.technical.first_touch, "technical", "first_touch");
            check!(mapped.technical.free_kicks, "technical", "free_kick_taking");
            check!(mapped.technical.heading, "technical", "heading");
            check!(mapped.technical.long_shots, "technical", "long_shots");
            check!(mapped.technical.long_throws, "technical", "long_throws");
            check!(mapped.technical.marking, "technical", "marking");
            check!(mapped.technical.passing, "technical", "passing");
            check!(mapped.technical.penalty_taking, "technical", "penalty_taking");
            check!(mapped.technical.tackling, "technical", "tackling");
            check!(mapped.technical.technique, "technical", "technique");

            // Mental: 14 fields.
            check!(mapped.mental.aggression, "mental", "aggression");
            check!(mapped.mental.anticipation, "mental", "anticipation");
            check!(mapped.mental.bravery, "mental", "bravery");
            check!(mapped.mental.composure, "mental", "composure");
            check!(mapped.mental.concentration, "mental", "concentration");
            check!(mapped.mental.decisions, "mental", "decisions");
            check!(mapped.mental.determination, "mental", "determination");
            check!(mapped.mental.flair, "mental", "flair");
            check!(mapped.mental.leadership, "mental", "leadership");
            check!(mapped.mental.off_the_ball, "mental", "off_the_ball");
            check!(mapped.mental.positioning, "mental", "positioning");
            check!(mapped.mental.teamwork, "mental", "teamwork");
            check!(mapped.mental.vision, "mental", "vision");
            check!(mapped.mental.work_rate, "mental", "work_rate");

            // Physical: 8 fields.
            check!(mapped.physical.acceleration, "physical", "acceleration");
            check!(mapped.physical.agility, "physical", "agility");
            check!(mapped.physical.balance, "physical", "balance");
            check!(mapped.physical.jumping, "physical", "jumping_reach");
            check!(mapped.physical.natural_fitness, "physical", "natural_fitness");
            check!(mapped.physical.pace, "physical", "pace");
            check!(mapped.physical.stamina, "physical", "stamina");
            check!(mapped.physical.strength, "physical", "strength");

            // Goalkeeper: 11 FM fields + two documented technical-source aliases.
            // Outfield players must retain all 13 Open Football goalkeeper defaults.
            let goalkeeper_values = [
                ("aerial_reach", mapped.goalkeeping.aerial_reach, defaults.goalkeeping.aerial_reach),
                ("command_of_area", mapped.goalkeeping.command_of_area, defaults.goalkeeping.command_of_area),
                ("communication", mapped.goalkeeping.communication, defaults.goalkeeping.communication),
                ("eccentricity", mapped.goalkeeping.eccentricity, defaults.goalkeeping.eccentricity),
                ("first_touch", mapped.goalkeeping.first_touch, defaults.goalkeeping.first_touch),
                ("handling", mapped.goalkeeping.handling, defaults.goalkeeping.handling),
                ("kicking", mapped.goalkeeping.kicking, defaults.goalkeeping.kicking),
                ("one_on_ones", mapped.goalkeeping.one_on_ones, defaults.goalkeeping.one_on_ones),
                ("passing", mapped.goalkeeping.passing, defaults.goalkeeping.passing),
                ("punching", mapped.goalkeeping.punching, defaults.goalkeeping.punching),
                ("reflexes", mapped.goalkeeping.reflexes, defaults.goalkeeping.reflexes),
                ("rushing_out", mapped.goalkeeping.rushing_out, defaults.goalkeeping.rushing_out),
                ("throwing", mapped.goalkeeping.throwing, defaults.goalkeeping.throwing),
            ];

            if position == "GK" {
                goalkeeper_players += 1;
                check!(mapped.goalkeeping.aerial_reach, "goalkeeping", "aerial_reach");
                check!(mapped.goalkeeping.command_of_area, "goalkeeping", "command_of_area");
                check!(mapped.goalkeeping.communication, "goalkeeping", "communication");
                check!(mapped.goalkeeping.eccentricity, "goalkeeping", "eccentricity");
                check!(mapped.goalkeeping.first_touch, "technical", "first_touch");
                check!(mapped.goalkeeping.handling, "goalkeeping", "handling");
                check!(mapped.goalkeeping.kicking, "goalkeeping", "kicking");
                check!(mapped.goalkeeping.one_on_ones, "goalkeeping", "one_on_ones");
                check!(mapped.goalkeeping.passing, "technical", "passing");
                check!(mapped.goalkeeping.punching, "goalkeeping", "punching");
                check!(mapped.goalkeeping.reflexes, "goalkeeping", "reflexes");
                check!(mapped.goalkeeping.rushing_out, "goalkeeping", "rushing_out");
                check!(mapped.goalkeeping.throwing, "goalkeeping", "throwing");
            } else {
                field_players += 1;
                for (field, actual, default_value) in goalkeeper_values {
                    let error = (actual - default_value).abs();
                    assert!(
                        error <= 0.0001,
                        "UNEXPECTED_OUTFIELD_GOALKEEPER_SKILL player_id={} field={} actual={:.6} default={:.6}",
                        player_id, field, actual, default_value
                    );
                    checked += 1;
                }
            }

            assert_eq!(
                checked,
                49,
                "unexpected mapped skill field count for player_id={}",
                player_id
            );
            total_fields_checked += checked;

            println!(
                "[FC_Sim][PlayerMapping715] player_id={} name={} position={} fields_checked={} result=PASS",
                player_id, name, position, checked
            );
        }

        assert_eq!(goalkeeper_players + field_players, 715);
        assert_eq!(total_fields_checked, 715 * 49);

        println!(
            "[FC_SIM_PLAYER_MAPPING_AUDIT_SUMMARY] players={} fields_checked={} goalkeepers={} field_players={} mismatches=0 result=PASS",
            players.len(),
            total_fields_checked,
            goalkeeper_players,
            field_players
        );
    }
}
'@

    # Append UTF-8 text without rewriting the existing source file.
    [System.IO.File]::AppendAllText(
        $libPath,
        [Environment]::NewLine + $rustModule + [Environment]::NewLine,
        [System.Text.Encoding]::UTF8
    )
    Write-Host "Added full 715-player production-mapping regression test."
}
else {
    Write-Host "Full 715-player regression test already exists; no source change made."
}

Push-Location $repoRoot
try {
    git diff --check
    if ($LASTEXITCODE -ne 0) {
        throw "git diff --check failed. Fix whitespace errors before testing."
    }

    Write-Host "Running all Rust library tests; output: $logPath"
    & cargo test --manifest-path "native\Cargo.toml" --features standalone --lib -- --nocapture 2>&1 |
        Tee-Object -FilePath $logPath
    $testExitCode = $LASTEXITCODE

    if ($testExitCode -ne 0) {
        throw "cargo test failed with exit code $testExitCode. See $logPath"
    }

    $logText = [System.IO.File]::ReadAllText($logPath)
    if ($logText -notmatch '\[FC_SIM_PLAYER_MAPPING_AUDIT_SUMMARY\] players=715 fields_checked=35035 .*mismatches=0 result=PASS') {
        throw "Cargo tests exited successfully, but the expected 715-player audit summary was not found. Inspect $logPath"
    }

    Write-Host ""
    Write-Host "LOCAL 715-PLAYER MAPPING AUDIT: PASS"
    Write-Host "Log: $logPath"
}
finally {
    Pop-Location
}
