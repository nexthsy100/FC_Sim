use open_football_core::shot_decision_math::{
    ShotDecisionInput, ShotDecisionMath, ShotDecisionParameters, ShotRollOutcome,
};
use serde_json::Value;
use std::collections::BTreeMap;
use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, BufWriter, Write};
use std::path::Path;

fn number(row: &Value, key: &str) -> Result<f32, String> {
    row.get(key).and_then(Value::as_f64).map(|v| v as f32)
        .ok_or_else(|| format!("missing/invalid numeric field: {key}"))
}
fn integer(row: &Value, key: &str) -> Result<u64, String> {
    row.get(key).and_then(Value::as_u64)
        .ok_or_else(|| format!("missing/invalid integer field: {key}"))
}
fn boolean(row: &Value, key: &str) -> Result<bool, String> {
    row.get(key).and_then(Value::as_bool)
        .ok_or_else(|| format!("missing/invalid boolean field: {key}"))
}
fn parse_input(row: &Value) -> Result<(ShotDecisionInput, String, String, String), String> {
    if integer(row, "schema_version")? != 2 {
        return Err("shared Rust replay currently requires schema_version=2".into());
    }
    let baseline_value = row.get("baseline_outcome").and_then(Value::as_str)
        .map(str::to_ascii_uppercase);
    if let Some(value) = &baseline_value {
        if !matches!(value.as_str(), "SHOOT" | "PASS" | "HOLD") {
            return Err("baseline_outcome must be SHOOT, PASS, or HOLD".into());
        }
    }
    let shots_so_far = u32::try_from(integer(row, "shots_so_far")?)
        .map_err(|_| "shots_so_far exceeds u32".to_string())?;
    let input = ShotDecisionInput {
        distance: number(row, "distance")?,
        angle_clarity: number(row, "angle_clarity")?,
        angle_quality: number(row, "angle_quality")?,
        corridor_clarity: number(row, "corridor_clarity")?,
        reach: number(row, "reach")?,
        stretched: number(row, "stretched")?,
        physical_balance: number(row, "physical_balance")?,
        first_time: number(row, "first_time")?,
        sight_cover: number(row, "sight_cover")?,
        pressure: number(row, "pressure")?,
        selection: number(row, "selection")?,
        boldness: number(row, "boldness")?,
        risk: number(row, "risk")?,
        striking_range: number(row, "striking_range")?,
        shots_so_far,
        spread: number(row, "spread")?,
        bar_population: number(row, "bar_population")?,
        match_time_ms: integer(row, "match_time_ms")?,
        opponent_recently_conceded: boolean(row, "opponent_recently_conceded")?,
        own_recently_conceded: boolean(row, "own_recently_conceded")?,
        better_placed: if row.get("gate_model_version").and_then(Value::as_u64) == Some(1) {
            ShotDecisionMath::better_placed_outlet(
                number(row, "distance")?,
                if boolean(row, "outlet_available")? { Some(number(row, "outlet_goal_distance")?) } else { None },
                number(row, "decisions")?,
                boolean(row, "outlet_unmarked")?,
            )
        } else { boolean(row, "better_placed")? },
        release_eligible: if row.get("gate_model_version").and_then(Value::as_u64) == Some(1) {
            ShotDecisionMath::release_is_eligible(
                number(row, "distance")?,
                number(row, "comfortable")?,
                if boolean(row, "outlet_available")? { Some(number(row, "outlet_goal_distance")?) } else { None },
                boolean(row, "immediate_pressure")?,
            )
        } else { boolean(row, "release_eligible")? },
    };
    let numeric = [
        input.distance, input.angle_clarity, input.angle_quality, input.corridor_clarity,
        input.reach, input.stretched, input.physical_balance, input.first_time,
        input.sight_cover, input.pressure, input.selection, input.boldness, input.risk,
        input.striking_range, input.spread, input.bar_population,
    ];
    if numeric.iter().any(|v| !v.is_finite()) {
        return Err("non-finite numeric input".into());
    }
    if input.distance < 0.0 || input.striking_range <= 0.0 || input.bar_population < 0.0 {
        return Err("distance, striking_range, or bar_population is outside valid range".into());
    }
    let baseline = baseline_value.unwrap_or_else(|| {
        outcome_name(ShotDecisionMath::evaluate(input, ShotDecisionParameters::default()).outcome).to_string()
    });
    let gate_case = row.get("gate_case").and_then(Value::as_str).map(str::to_string)
        .unwrap_or_else(|| if input.better_placed { "BETTER_PLACED".into() }
            else if input.release_eligible { "RELEASE_ELIGIBLE".into() }
            else { "NO_RELEASE".into() });
    let opportunity_key = row.get("opportunity_key").and_then(Value::as_str).unwrap_or("").to_string();
    Ok((input, baseline, gate_case, opportunity_key))
}
fn validate_release_gate_coverage(release_gate_inputs: usize, required: bool) -> Result<(), String> {
    if required && release_gate_inputs == 0 {
        return Err("release gate coverage is zero; refusing to report an untested three-way decision lab".into());
    }
    Ok(())
}
fn outcome_name(outcome: ShotRollOutcome) -> &'static str {
    match outcome {
        ShotRollOutcome::Shoot => "SHOOT",
        ShotRollOutcome::Pass => "PASS",
        ShotRollOutcome::Hold => "HOLD",
    }
}
fn csv_escape(value: &str) -> String {
    format!("\"{}\"", value.replace('"', "\"\""))
}
fn distance_band(distance: f32) -> usize {
    if distance <= 100.0 { 0 } else if distance <= 184.0 { 1 }
    else if distance <= 230.0 { 2 } else { 3 }
}
fn band_name(index: usize) -> &'static str {
    ["CLOSE_LE_100", "BOX_101_184", "MID_185_230", "LONG_GT_230"][index]
}
fn decision_reason(input: ShotDecisionInput, appetite: f32, threshold: f32) -> &'static str {
    if appetite >= threshold { "APPETITE_REACHED_SHOOT" }
    else if input.better_placed { "BETTER_PLACED_PASS" }
    else if input.release_eligible { "RELEASE_ELIGIBLE_PASS" }
    else { "NO_RELEASE_GATE_HOLD" }
}
fn scenario_class(input: ShotDecisionInput, gate_case: &str) -> String {
    let distance = if input.distance <= 100.0 { "CLOSE" }
        else if input.distance <= 184.0 { "BOX" }
        else if input.distance <= 230.0 { "MID_RANGE" }
        else { "LONG_RANGE" };
    format!("{distance}_{gate_case}")
}
fn candidate_default() -> ShotDecisionParameters {
    let mut p = ShotDecisionParameters::default();
    p.shot_bar_base = 0.800;
    p.shot_settle_ms = 780_000;
    p.first_time_cost = 0.740;
    p.stretch_cost = 0.420;
    p.box_relief = 0.235;
    p.close_range_relief = 0.480;
    p.long_range_relief = 0.155;
    p.long_range_floor = 0.190;
    p.history_start_shots = 15;
    p.history_step_penalty = 0.037;
    p.history_floor = 0.375;
    p
}
fn profiles() -> Vec<(&'static str, ShotDecisionParameters)> {
    let fc = ShotDecisionParameters::default();
    let mut midpoint = fc;
    midpoint.shot_bar_base = 0.790;
    midpoint.shot_settle_ms = 750_000;
    midpoint.first_time_cost = 0.700;
    midpoint.stretch_cost = 0.400;
    midpoint.box_relief = 0.240;
    midpoint.close_range_relief = 0.500;
    midpoint.long_range_relief = 0.160;
    midpoint.long_range_floor = 0.175;
    midpoint.history_start_shots = 15;
    midpoint.history_step_penalty = 0.035;
    midpoint.history_floor = 0.400;

    let base = candidate_default();
    let mut balanced_relaxed = base;
    balanced_relaxed.shot_bar_base = 0.780;
    balanced_relaxed.first_time_cost = 0.680;
    balanced_relaxed.stretch_cost = 0.380;
    balanced_relaxed.box_relief = 0.255;
    balanced_relaxed.close_range_relief = 0.520;
    balanced_relaxed.long_range_relief = 0.175;

    let mut balanced_strict = base;
    balanced_strict.shot_bar_base = 0.830;
    balanced_strict.first_time_cost = 0.800;
    balanced_strict.stretch_cost = 0.470;
    balanced_strict.box_relief = 0.210;
    balanced_strict.close_range_relief = 0.440;
    balanced_strict.long_range_relief = 0.130;

    let mut release_friendly = base;
    release_friendly.shot_bar_base = 0.770;
    release_friendly.box_relief = 0.285;
    release_friendly.close_range_relief = 0.580;
    release_friendly.long_range_relief = 0.200;
    release_friendly.long_range_floor = 0.160;

    let mut release_conservative = base;
    release_conservative.shot_bar_base = 0.840;
    release_conservative.box_relief = 0.200;
    release_conservative.close_range_relief = 0.400;
    release_conservative.long_range_relief = 0.120;
    release_conservative.long_range_floor = 0.230;

    let mut composure_friendly = base;
    composure_friendly.first_time_cost = 0.600;
    composure_friendly.stretch_cost = 0.320;

    let mut composure_strict = base;
    composure_strict.first_time_cost = 0.880;
    composure_strict.stretch_cost = 0.520;

    let mut settle_short = base;
    settle_short.shot_settle_ms = 450_000;
    let mut settle_long = base;
    settle_long.shot_settle_ms = 1_200_000;

    let mut history_light = base;
    history_light.history_start_shots = 18;
    history_light.history_step_penalty = 0.025;
    history_light.history_floor = 0.500;
    let mut history_heavy = base;
    history_heavy.history_start_shots = 12;
    history_heavy.history_step_penalty = 0.055;
    history_heavy.history_floor = 0.250;

    let mut pressure_responsive = base;
    pressure_responsive.shot_bar_base = 0.790;
    pressure_responsive.first_time_cost = 0.700;
    pressure_responsive.stretch_cost = 0.390;
    pressure_responsive.close_range_relief = 0.520;
    pressure_responsive.long_range_relief = 0.170;

    let mut result = vec![
        ("candidate_default", base),
        ("fc_sim_default_reference", fc),
        ("fc_sim_candidate_midpoint", midpoint),
        ("balanced_relaxed", balanced_relaxed),
        ("balanced_strict", balanced_strict),
        ("release_friendly", release_friendly),
        ("release_conservative", release_conservative),
        ("composure_friendly", composure_friendly),
        ("composure_strict", composure_strict),
        ("settle_short", settle_short),
        ("settle_long", settle_long),
        ("history_light", history_light),
        ("history_heavy", history_heavy),
        ("pressure_responsive", pressure_responsive),
    ];
    result.extend(epl_factorial_profiles());
    let epl_reference = epl_reference_parameters();
    let mut epl_settle_short = epl_reference;
    epl_settle_short.shot_settle_ms = 450_000;
    let mut epl_settle_long = epl_reference;
    epl_settle_long.shot_settle_ms = 1_200_000;
    let mut epl_history_light = epl_reference;
    epl_history_light.history_start_shots = 18;
    epl_history_light.history_step_penalty = 0.025;
    epl_history_light.history_floor = 0.500;
    let mut epl_history_heavy = epl_reference;
    epl_history_heavy.history_start_shots = 12;
    epl_history_heavy.history_step_penalty = 0.055;
    epl_history_heavy.history_floor = 0.250;
    let mut epl_all_four = epl_reference;
    epl_all_four.shot_bar_base = 0.840;
    epl_all_four.box_relief = 0.260;
    epl_all_four.stretch_cost = 0.350;
    epl_all_four.first_time_cost = 0.600;
    let mut epl_all_four_settle_short = epl_all_four;
    epl_all_four_settle_short.shot_settle_ms = 450_000;
    let mut epl_all_four_settle_long = epl_all_four;
    epl_all_four_settle_long.shot_settle_ms = 1_200_000;
    let mut epl_all_four_history_light = epl_all_four;
    epl_all_four_history_light.history_start_shots = 18;
    epl_all_four_history_light.history_step_penalty = 0.025;
    epl_all_four_history_light.history_floor = 0.500;
    let mut epl_all_four_history_heavy = epl_all_four;
    epl_all_four_history_heavy.history_start_shots = 12;
    epl_all_four_history_heavy.history_step_penalty = 0.055;
    epl_all_four_history_heavy.history_floor = 0.250;
    result.extend([
        ("epl_settle_short", epl_settle_short),
        ("epl_settle_long", epl_settle_long),
        ("epl_history_light", epl_history_light),
        ("epl_history_heavy", epl_history_heavy),
        ("epl_all_four_settle_short", epl_all_four_settle_short),
        ("epl_all_four_settle_long", epl_all_four_settle_long),
        ("epl_all_four_history_light", epl_all_four_history_light),
        ("epl_all_four_history_heavy", epl_all_four_history_heavy),
    ]);
    result
}

fn epl_reference_parameters() -> ShotDecisionParameters {
    // Pin the EPL comparison baseline independently of FC_Sim production defaults.
    let mut p = ShotDecisionParameters::default();
    p.shot_bar_base = 0.855;
    p.box_relief = 0.220;
    p.stretch_cost = 0.450;
    p.first_time_cost = 0.800;
    p
}

fn epl_factorial_profiles() -> Vec<(&'static str, ShotDecisionParameters)> {
    // 2^4 controlled design around the pinned EPL reference baseline.
    // Bit 0: shot_bar_base .840; bit 1: box_relief .260;
    // bit 2: stretch_cost .350; bit 3: first_time_cost .600.
    let combinations: [(&str, u8); 16] = [
        ("epl_reference", 0),
        ("epl_shot_bar", 1),
        ("epl_box_relief", 2),
        ("epl_shot_bar_box_relief", 3),
        ("epl_stretch_cost", 4),
        ("epl_shot_bar_stretch_cost", 5),
        ("epl_box_relief_stretch_cost", 6),
        ("epl_shot_bar_box_relief_stretch_cost", 7),
        ("epl_first_time_cost", 8),
        ("epl_shot_bar_first_time_cost", 9),
        ("epl_box_relief_first_time_cost", 10),
        ("epl_shot_bar_box_relief_first_time_cost", 11),
        ("epl_stretch_cost_first_time_cost", 12),
        ("epl_shot_bar_stretch_cost_first_time_cost", 13),
        ("epl_box_relief_stretch_cost_first_time_cost", 14),
        ("epl_all_four", 15),
    ];
    combinations.iter().map(|(name, mask)| {
        let mut p = epl_reference_parameters();
        if mask & 1 != 0 { p.shot_bar_base = 0.840; }
        if mask & 2 != 0 { p.box_relief = 0.260; }
        if mask & 4 != 0 { p.stretch_cost = 0.350; }
        if mask & 8 != 0 { p.first_time_cost = 0.600; }
        (*name, p)
    }).collect()
}
fn validate_parameters(p: ShotDecisionParameters) -> Result<(), String> {
    let vals = [
        p.shot_bar_base, p.first_time_cost, p.stretch_cost, p.box_relief,
        p.close_range_relief, p.long_range_relief, p.long_range_floor,
        p.history_step_penalty, p.history_floor,
    ];
    if vals.iter().any(|v| !v.is_finite()) { return Err("profile contains non-finite tuning value".into()); }
    if !(0.5..=1.2).contains(&p.shot_bar_base)
        || p.shot_settle_ms > 1_800_000
        || !(0.0..=1.0).contains(&p.first_time_cost)
        || !(0.0..=1.0).contains(&p.stretch_cost)
        || !(0.0..=1.0).contains(&p.box_relief)
        || !(0.0..=1.0).contains(&p.close_range_relief)
        || !(0.0..=1.0).contains(&p.long_range_relief)
        || !(0.0..=1.0).contains(&p.long_range_floor)
        || !(0.0..=1.0).contains(&p.history_step_penalty)
        || !(0.0..=1.0).contains(&p.history_floor)
        || p.history_start_shots > 100
    {
        return Err("profile value outside allowed range".into());
    }
    Ok(())
}
fn run_parameter_effects(rows: &[(ShotDecisionInput, String, String, String)], path: &str, baseline_parameters: ShotDecisionParameters) -> Result<(), String> {
    let (shot_bar_value, shot_bar_change): (f32, fn(ShotDecisionParameters) -> ShotDecisionParameters) =
        if baseline_parameters.shot_bar_base >= 0.850 {
            (0.840, |mut p| { p.shot_bar_base = 0.840; p })
        } else {
            (0.760, |mut p| { p.shot_bar_base = 0.760; p })
        };
    let cases: [(&str, f32, fn(ShotDecisionParameters) -> ShotDecisionParameters); 11] = [
        ("shot_bar_base", shot_bar_value, shot_bar_change),
        ("shot_settle_ms", 600000.0, |mut p| { p.shot_settle_ms = 600000; p }),
        ("first_time_cost", 0.600, |mut p| { p.first_time_cost = 0.600; p }),
        ("stretch_cost", 0.350, |mut p| { p.stretch_cost = 0.350; p }),
        ("box_relief", 0.260, |mut p| { p.box_relief = 0.260; p }),
        ("close_range_relief", 0.550, |mut p| { p.close_range_relief = 0.550; p }),
        ("long_range_relief", 0.180, |mut p| { p.long_range_relief = 0.180; p }),
        ("long_range_floor", 0.150, |mut p| { p.long_range_floor = 0.150; p }),
        ("history_start_shots", 16.0, |mut p| { p.history_start_shots = 16; p }),
        ("history_step_penalty", 0.030, |mut p| { p.history_step_penalty = 0.030; p }),
        ("history_floor", 0.450, |mut p| { p.history_floor = 0.450; p }),
    ];
    let output = Path::new(path);
    if let Some(parent) = output.parent() {
        if !parent.as_os_str().is_empty() { fs::create_dir_all(parent).map_err(|e| e.to_string())?; }
    }
    let file = File::create(output).map_err(|e| e.to_string())?;
    let mut writer = BufWriter::new(file);
    writeln!(writer, "parameter,comparison_value,opportunities,shoot_delta,pass_delta,hold_delta,decision_flips,mean_appetite_delta,mean_threshold_delta")
        .map_err(|e| e.to_string())?;
    for (name, value, change) in cases {
        let candidate = change(baseline_parameters);
        validate_parameters(candidate)?;
        let mut base_counts = [0i64; 3];
        let mut next_counts = [0i64; 3];
        let mut flips = 0u64;
        let mut appetite_delta = 0.0f64;
        let mut threshold_delta = 0.0f64;
        for (input, _, _, _) in rows {
            let base = ShotDecisionMath::evaluate(*input, baseline_parameters);
            let next = ShotDecisionMath::evaluate(*input, candidate);
            let bi = match base.outcome { ShotRollOutcome::Shoot => 0, ShotRollOutcome::Pass => 1, ShotRollOutcome::Hold => 2 };
            let ni = match next.outcome { ShotRollOutcome::Shoot => 0, ShotRollOutcome::Pass => 1, ShotRollOutcome::Hold => 2 };
            base_counts[bi] += 1;
            next_counts[ni] += 1;
            if bi != ni { flips += 1; }
            appetite_delta += f64::from(next.appetite - base.appetite);
            threshold_delta += f64::from(next.threshold - base.threshold);
        }
        let n = rows.len() as f64;
        writeln!(writer, "{},{:.3},{},{},{},{},{},{:.6},{:.6}",
            name, value, rows.len(),
            next_counts[0] - base_counts[0], next_counts[1] - base_counts[1],
            next_counts[2] - base_counts[2], flips,
            appetite_delta / n, threshold_delta / n,
        ).map_err(|e| e.to_string())?;
    }
    writer.flush().map_err(|e| e.to_string())?;
    println!("[PASS] PARAMETER_EFFECT_REPORT={path}");
    println!("[INFO] EFFECT_METHOD=ONE_PARAMETER_AT_A_TIME_FROM_SELECTED_BASELINE");
    Ok(())
}

fn run() -> Result<(), String> {
    let mut input_path = None;
    let mut output_path = String::from("Log/shot_decision_profiles.csv");
    let mut effects_path = String::from("Log/shot_decision_parameter_effects.csv");
    let mut opportunities_path = String::from("Log/shot_decision_opportunities.csv");
    let mut selected = String::from("all");
    let mut require_release_gate = false;
    let mut baseline_profile = String::from("candidate_default");
    let mut skip_parameter_effects = false;
    let mut args = env::args().skip(1);
    while let Some(arg) = args.next() {
        let value = args.next().ok_or_else(|| format!("missing value for {arg}"))?;
        match arg.as_str() {
            "--require-release-gate" => {
                require_release_gate = value.parse::<bool>()
                    .map_err(|_| "--require-release-gate must be true or false".to_string())?;
            }
            "--baseline-profile" => baseline_profile = value,
            "--skip-parameter-effects" => {
                skip_parameter_effects = value.parse::<bool>()
                    .map_err(|_| "--skip-parameter-effects must be true or false".to_string())?;
            }
            "--input" => input_path = Some(value),
            "--output" => output_path = value,
            "--effects-output" => effects_path = value,
            "--opportunities-output" => opportunities_path = value,
            "--profiles" => selected = value,
            _ => return Err(format!("unknown argument: {arg}")),
        }
    }
    let input_path = input_path.ok_or("--input is required")?;
    let all_profiles = profiles();
    let baseline_parameters = all_profiles.iter()
        .find(|(name, _)| *name == baseline_profile.as_str())
        .map(|(_, parameters)| *parameters)
        .ok_or_else(|| format!("unknown baseline profile: {baseline_profile}"))?;
    let wanted: Vec<&str> = selected.split(',').map(str::trim).collect();
    let chosen: Vec<(&str, ShotDecisionParameters)> = all_profiles.into_iter()
        .filter(|(name, _)| wanted.contains(name) || wanted.contains(&"all"))
        .collect();
    if chosen.is_empty() { return Err(format!("no known profiles selected: {selected}")); }
    let selected_profile_count = chosen.len();
    for (_, p) in &chosen { validate_parameters(*p)?; }

    let file = File::open(&input_path).map_err(|e| format!("{input_path}: {e}"))?;
    let reader = BufReader::new(file);
    let mut rows = Vec::new();
    for (index, line) in reader.lines().enumerate() {
        let line = line.map_err(|e| e.to_string())?;
        if line.trim().is_empty() { continue; }
        let value: Value = serde_json::from_str(&line)
            .map_err(|e| format!("{input_path}:{}: {e}", index + 1))?;
        rows.push(parse_input(&value).map_err(|e| format!("{input_path}:{}: {e}", index + 1))?);
    }
    if rows.is_empty() { return Err("input contains no opportunity records".into()); }
    let mut opportunity_keys = std::collections::BTreeSet::new();
    for (_, _, _, key) in &rows {
        if key.trim().is_empty() { return Err("input row is missing opportunity_key; stable outcome join is required".into()); }
        if !opportunity_keys.insert(key.clone()) { return Err(format!("duplicate opportunity_key: {key}")); }
    }
    let release_gate_inputs = rows.iter().filter(|(input, _, _, _)| input.release_eligible).count();
    let better_placed_gate_inputs = rows.iter().filter(|(input, _, _, _)| input.better_placed).count();
    let any_pass_gate_inputs = rows.iter().filter(|(input, _, _, _)| input.better_placed || input.release_eligible).count();
    validate_release_gate_coverage(release_gate_inputs, require_release_gate)?;
    println!("[INFO] RELEASE_GATE_COVERAGE_REQUIRED={require_release_gate}");
    if require_release_gate {
        println!("[PASS] RELEASE_GATE_ELIGIBLE_INPUTS={release_gate_inputs}");
    } else {
        println!("[INFO] RELEASE_GATE_ELIGIBLE_INPUTS={release_gate_inputs} (coverage check not required for focused boundary corpus)");
    }
    println!("[PASS] BETTER_PLACED_GATE_INPUTS={better_placed_gate_inputs}");
    println!("[INFO] NO_PASS_GATE_INPUTS={}", rows.len() - any_pass_gate_inputs);

    let output = Path::new(&output_path);
    if let Some(parent) = output.parent() {
        if !parent.as_os_str().is_empty() { fs::create_dir_all(parent).map_err(|e| e.to_string())?; }
    }
    let file = File::create(output).map_err(|e| e.to_string())?;
    let mut writer = BufWriter::new(file);
    writeln!(writer, "profile,shot_bar_base,shot_settle_ms,first_time_cost,stretch_cost,box_relief,close_range_relief,long_range_relief,long_range_floor,history_start_shots,history_step_penalty,history_floor,opportunities,shoot,pass,hold,flips,flip_detail,baseline_mismatches,shoot_rate_pct,mean_appetite,mean_threshold,close_shoot,close_pass,close_hold,box_shoot,box_pass,box_hold,mid_shoot,mid_pass,mid_hold,long_shoot,long_pass,long_hold")
        .map_err(|e| e.to_string())?;

    let opportunity_file = File::create(&opportunities_path).map_err(|e| e.to_string())?;
    let mut opportunity_writer = BufWriter::new(opportunity_file);
    writeln!(opportunity_writer, "profile,opportunity_key,opportunity_index,scenario_class,distance,angle_clarity,angle_quality,corridor_clarity,reach,stretched,physical_balance,first_time,sight_cover,pressure,selection,boldness,risk,striking_range,shots_so_far,spread,bar_population,match_time_ms,better_placed,release_eligible,poise,urge,desire,situational,shot_history,appetite,range_ease,threshold,outcome,decision_reason")
        .map_err(|e| e.to_string())?;

    let mut total_mismatches = 0u64;
    for (name, parameters) in chosen {
        let mut counts = [0u64; 3];
        let mut band_counts = [[0u64; 3]; 4];
        let mut flips: BTreeMap<String, u64> = BTreeMap::new();
        let mut appetite_sum = 0.0_f64;
        let mut threshold_sum = 0.0_f64;
        let mut mismatches = 0u64;
        for (opportunity_index, (input, baseline, gate_case, opportunity_key)) in rows.iter().enumerate() {
            let result = ShotDecisionMath::evaluate(*input, parameters);
            let outcome = outcome_name(result.outcome);
            writeln!(opportunity_writer,
                "{},{},{},{},{:.1},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{:.1},{},{:.4},{:.4},{},{},{},{:.6},{:.6},{:.6},{:.6},{:.6},{:.6},{:.6},{:.6},{},{}",
                name, csv_escape(opportunity_key), opportunity_index + 1, scenario_class(*input, gate_case), input.distance,
                input.angle_clarity, input.angle_quality, input.corridor_clarity,
                input.reach, input.stretched, input.physical_balance, input.first_time,
                input.sight_cover, input.pressure, input.selection, input.boldness, input.risk,
                input.striking_range, input.shots_so_far, input.spread, input.bar_population,
                input.match_time_ms, input.better_placed, input.release_eligible,
                result.poise, result.urge, result.desire, result.situational,
                result.shot_history, result.appetite, result.range_ease, result.threshold,
                outcome, decision_reason(*input, result.appetite, result.threshold),
            ).map_err(|e| e.to_string())?;
            let oi = match outcome { "SHOOT" => 0, "PASS" => 1, _ => 2 };
            counts[oi] += 1;
            band_counts[distance_band(input.distance)][oi] += 1;
            let candidate_outcome = outcome_name(ShotDecisionMath::evaluate(*input, baseline_parameters).outcome);
            if outcome != candidate_outcome {
                *flips.entry(format!("{candidate_outcome}->{outcome}")).or_default() += 1;
            }
            if name == "fc_sim_default_reference" && outcome != baseline { mismatches += 1; }
            appetite_sum += f64::from(result.appetite);
            threshold_sum += f64::from(result.threshold);
        }
        total_mismatches += mismatches;
        let flip_count: u64 = flips.values().sum();
        let details = flips.iter().map(|(key, value)| format!("{key}:{value}")).collect::<Vec<_>>().join(";");
        let total = rows.len() as f64;
        let shoot_rate = counts[0] as f64 * 100.0 / total;
        writeln!(
            writer,
            "{},{:.3},{},{:.3},{:.3},{:.3},{:.3},{:.3},{:.3},{},{:.3},{:.3},{},{},{},{},{},{},{},{:.2},{:.6},{:.6},{},{},{},{},{},{},{},{},{},{},{},{}",
            name, parameters.shot_bar_base, parameters.shot_settle_ms,
            parameters.first_time_cost, parameters.stretch_cost, parameters.box_relief,
            parameters.close_range_relief, parameters.long_range_relief, parameters.long_range_floor,
            parameters.history_start_shots, parameters.history_step_penalty, parameters.history_floor,
            rows.len(), counts[0], counts[1], counts[2], flip_count, csv_escape(&details), mismatches,
            shoot_rate, appetite_sum / total, threshold_sum / total,
            band_counts[0][0], band_counts[0][1], band_counts[0][2],
            band_counts[1][0], band_counts[1][1], band_counts[1][2],
            band_counts[2][0], band_counts[2][1], band_counts[2][2],
            band_counts[3][0], band_counts[3][1], band_counts[3][2],
        ).map_err(|e| e.to_string())?;
        println!(
            "PROFILE={name} CASES={} SHOOT={} PASS={} HOLD={} FLIPS={} SHOOT_RATE={:.2}% BASELINE_MISMATCHES={}",
            rows.len(), counts[0], counts[1], counts[2], flip_count, shoot_rate, mismatches,
        );
        for band in 0..4 {
            println!("  DISTANCE={} SHOOT={} PASS={} HOLD={}", band_name(band),
                band_counts[band][0], band_counts[band][1], band_counts[band][2]);
        }
    }
    writer.flush().map_err(|e| e.to_string())?;
    opportunity_writer.flush().map_err(|e| e.to_string())?;
    if !skip_parameter_effects {
        run_parameter_effects(&rows, &effects_path, baseline_parameters)?;
        println!("[INFO] PARAMETER_EFFECT_BASELINE={baseline_profile}");
    } else {
        println!("[INFO] PARAMETER_EFFECTS=SKIPPED");
    }
    if total_mismatches > 0 {
        return Err(format!("FC_SIM_DEFAULT_REFERENCE_REPLAY_MISMATCHES={total_mismatches}"));
    }
    println!("[PASS] SHARED_RUST_PROFILE_REPORT={output_path}");
    println!("[PASS] OPPORTUNITY_LEVEL_REPORT={opportunities_path}");
    println!("[INFO] DATASET_OPPORTUNITIES={}", rows.len());
    println!("[INFO] PROFILE_OPPORTUNITY_ROWS={}", rows.len() * selected_profile_count);
    println!("[INFO] DISTANCE_BANDS=CLOSE<=100;BOX=101..184;MID=185..230;LONG>230");
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("[FAIL] {error}");
        std::process::exit(2);
    }
}


#[cfg(test)]
mod tests {
    use super::{epl_factorial_profiles, parse_input, profiles, validate_release_gate_coverage};
    use serde_json::json;

    fn gate_row(distance: f64, outlet_distance: f64, unmarked: bool, comfortable: f64, pressure: bool) -> serde_json::Value {
        json!({
            "schema_version": 2,
            "distance": distance,
            "angle_clarity": 0.8,
            "angle_quality": 0.8,
            "corridor_clarity": 0.8,
            "reach": 1.0,
            "stretched": 0.1,
            "physical_balance": 0.8,
            "first_time": 0.0,
            "sight_cover": 0.1,
            "pressure": 0.2,
            "selection": 0.8,
            "boldness": 1.0,
            "risk": 0.5,
            "striking_range": 360.0,
            "shots_so_far": 0,
            "spread": 0.5,
            "bar_population": 1.0,
            "match_time_ms": 900000,
            "opponent_recently_conceded": false,
            "own_recently_conceded": false,
            "gate_model_version": 1,
            "outlet_available": true,
            "outlet_goal_distance": outlet_distance,
            "outlet_unmarked": unmarked,
            "decisions": 0.5,
            "comfortable": comfortable,
            "immediate_pressure": pressure,
            "better_placed": false,
            "release_eligible": false
        })
    }

    #[test]
    fn parse_input_preserves_source_opportunity_key() {
        let mut row = gate_row(150.0, 150.0, false, 160.0, true);
        row["opportunity_key"] = json!("stable-player-001");
        let (_, _, _, key) = parse_input(&row).expect("keyed opportunity parses");
        assert_eq!(key, "stable-player-001");
    }

    #[test]
    fn epl_factorial_profiles_cover_full_two_to_four_design() {
        let items = epl_factorial_profiles();
        assert_eq!(items.len(), 16);
        assert_eq!(items[0].0, "epl_reference");
        let baseline = items[0].1;
        assert!((baseline.shot_bar_base - 0.855).abs() < 1e-6);
        assert_eq!(baseline.box_relief, 0.220);
        assert_eq!(baseline.stretch_cost, 0.450);
        assert_eq!(baseline.first_time_cost, 0.800);
        for (mask, (_, p)) in items.iter().enumerate() {
            assert_eq!(p.shot_bar_base, if mask & 1 != 0 { 0.840 } else { 0.855 });
            assert_eq!(p.box_relief, if mask & 2 != 0 { 0.260 } else { 0.220 });
            assert_eq!(p.stretch_cost, if mask & 4 != 0 { 0.350 } else { 0.450 });
            assert_eq!(p.first_time_cost, if mask & 8 != 0 { 0.600 } else { 0.800 });
        }
    }

    #[test]
    fn epl_settle_and_history_profiles_keep_other_defaults() {
        let all = profiles();
        let get = |name: &str| all.iter().find(|(n, _)| *n == name).unwrap().1;
        let baseline = get("epl_reference");
        let short = get("epl_settle_short");
        let long = get("epl_settle_long");
        let light = get("epl_history_light");
        let heavy = get("epl_history_heavy");
        assert_eq!(baseline.shot_settle_ms, 900_000);
        assert_eq!(short.shot_settle_ms, 450_000);
        assert_eq!(long.shot_settle_ms, 1_200_000);
        assert_eq!(short.shot_bar_base, baseline.shot_bar_base);
        assert_eq!(short.box_relief, baseline.box_relief);
        assert_eq!(short.stretch_cost, baseline.stretch_cost);
        assert_eq!(short.first_time_cost, baseline.first_time_cost);
        assert_eq!(long.box_relief, baseline.box_relief);
        assert_eq!(long.stretch_cost, baseline.stretch_cost);
        assert_eq!(long.first_time_cost, baseline.first_time_cost);
        assert_eq!(light.box_relief, baseline.box_relief);
        assert_eq!(light.stretch_cost, baseline.stretch_cost);
        assert_eq!(heavy.box_relief, baseline.box_relief);
        assert_eq!(heavy.stretch_cost, baseline.stretch_cost);
        assert_eq!(light.history_start_shots, 18);
        assert_eq!(heavy.history_start_shots, 12);
        assert_eq!(light.shot_bar_base, baseline.shot_bar_base);
        assert_eq!(heavy.box_relief, baseline.box_relief);
        let combined_short = get("epl_all_four_settle_short");
        let combined_heavy = get("epl_all_four_history_heavy");
        assert_eq!(combined_short.shot_bar_base, 0.840);
        assert_eq!(combined_short.shot_settle_ms, 450_000);
        assert_eq!(combined_heavy.box_relief, 0.260);
        assert_eq!(combined_heavy.history_start_shots, 12);
    }

    #[test]
    fn release_gate_coverage_is_required_only_for_full_decision_corpus() {
        assert!(validate_release_gate_coverage(0, false).is_ok());
        assert!(validate_release_gate_coverage(1, true).is_ok());
        assert!(validate_release_gate_coverage(0, true).is_err());
    }

    #[test]
    fn live_gate_model_parses_production_predicates() {
        let (better, _, _, _) = parse_input(&gate_row(240.0, 120.0, true, 160.0, false))
            .expect("better-placed scenario parses");
        assert!(better.better_placed);
        assert!(!better.release_eligible);

        let (marked, _, _, _) = parse_input(&gate_row(240.0, 120.0, false, 160.0, false))
            .expect("marked-outlet scenario parses");
        assert!(!marked.better_placed);

        let (release, _, _, _) = parse_input(&gate_row(150.0, 150.0, false, 160.0, true))
            .expect("pressured release scenario parses");
        assert!(!release.better_placed);
        assert!(release.release_eligible);

        let (backward, _, _, _) = parse_input(&gate_row(150.0, 174.0, false, 160.0, true))
            .expect("backward outlet scenario parses");
        assert!(!backward.release_eligible);
    }
}
