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

fn text<'a>(row: &'a Value, key: &str) -> Result<&'a str, String> {
    row.get(key).and_then(Value::as_str)
        .ok_or_else(|| format!("missing/invalid text field: {key}"))
}

fn parse_input(row: &Value) -> Result<(ShotDecisionInput, String), String> {
    if integer(row, "schema_version")? != 2 {
        return Err("shared Rust replay currently requires schema_version=2".into());
    }
    let baseline = text(row, "baseline_outcome")?.to_ascii_uppercase();
    if !matches!(baseline.as_str(), "SHOOT" | "PASS" | "HOLD") {
        return Err("baseline_outcome must be SHOOT, PASS, or HOLD".into());
    }
    let shots_so_far = u32::try_from(integer(row, "shots_so_far")?)
        .map_err(|_| "shots_so_far exceeds u32".to_string())?;
    let match_time_ms = integer(row, "match_time_ms")?;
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
        match_time_ms,
        opponent_recently_conceded: boolean(row, "opponent_recently_conceded")?,
        own_recently_conceded: boolean(row, "own_recently_conceded")?,
        better_placed: boolean(row, "better_placed")?,
        release_eligible: boolean(row, "release_eligible")?,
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
    Ok((input, baseline))
}

fn parse_list<T: std::str::FromStr>(value: &str, name: &str) -> Result<Vec<T>, String> {
    let values: Result<Vec<T>, _> = value.split(',').map(str::trim).map(str::parse).collect();
    let values = values.map_err(|_| format!("invalid {name} list"))?;
    if values.is_empty() { return Err(format!("empty {name} list")); }
    Ok(values)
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

fn run() -> Result<(), String> {
    let mut input_path = None;
    let mut output_path = String::from("Log/shot_decision_shared.csv");
    let mut bars = String::from("0.760,0.820,0.900");
    let mut settles = String::from("0,450000,900000,1200000");
    let mut args = env::args().skip(1);
    while let Some(arg) = args.next() {
        let value = args.next().ok_or_else(|| format!("missing value for {arg}"))?;
        match arg.as_str() {
            "--input" => input_path = Some(value),
            "--output" => output_path = value,
            "--bars" => bars = value,
            "--settles" => settles = value,
            _ => return Err(format!("unknown argument: {arg}")),
        }
    }
    let input_path = input_path.ok_or("--input is required")?;
    let bases: Vec<f32> = parse_list(&bars, "shot_bar_base")?;
    let settle_values: Vec<u64> = parse_list(&settles, "shot_settle_ms")?;
    if bases.iter().any(|v| !v.is_finite() || !(0.5..=1.2).contains(v)) {
        return Err("shot_bar_base must be finite and between 0.5 and 1.2".into());
    }
    if settle_values.iter().any(|v| *v > 1_800_000) {
        return Err("shot_settle_ms must be between 0 and 1800000".into());
    }

    let file = File::open(&input_path).map_err(|e| format!("{input_path}: {e}"))?;
    let reader = BufReader::new(file);
    let mut rows = Vec::new();
    for (index, line) in reader.lines().enumerate() {
        let line = line.map_err(|e| e.to_string())?;
        if line.trim().is_empty() { continue; }
        let value: Value = serde_json::from_str(&line)
            .map_err(|e| format!("{input_path}:{}: {e}", index + 1))?;
        let (input, baseline) = parse_input(&value)
            .map_err(|e| format!("{input_path}:{}: {e}", index + 1))?;
        rows.push((input, baseline));
    }
    if rows.is_empty() { return Err("input contains no opportunity records".into()); }

    let output = Path::new(&output_path);
    if let Some(parent) = output.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
    }
    let file = File::create(output).map_err(|e| e.to_string())?;
    let mut writer = BufWriter::new(file);
    writeln!(writer, "shot_bar_base,shot_settle_ms,opportunities,shoot,pass,hold,flips,flip_detail,baseline_mismatches,shoot_rate_pct,mean_appetite,mean_threshold")
        .map_err(|e| e.to_string())?;

    let mut baseline_mismatch_total = 0u64;
    for base in bases {
        for settle in &settle_values {
            let parameters = ShotDecisionParameters { shot_bar_base: base, shot_settle_ms: *settle };
            let mut counts = [0u64; 3];
            let mut flips: BTreeMap<String, u64> = BTreeMap::new();
            let mut appetite_sum = 0.0_f64;
            let mut threshold_sum = 0.0_f64;
            let mut baseline_mismatches = 0u64;
            let check_baseline = (base - 0.82).abs() < 1e-6 && *settle == 900_000;
            for (input, baseline) in &rows {
                let result = ShotDecisionMath::evaluate(*input, parameters);
                let outcome = outcome_name(result.outcome);
                match outcome {
                    "SHOOT" => counts[0] += 1,
                    "PASS" => counts[1] += 1,
                    _ => counts[2] += 1,
                }
                if outcome != baseline {
                    *flips.entry(format!("{baseline}->{outcome}")).or_default() += 1;
                    if check_baseline { baseline_mismatches += 1; }
                }
                appetite_sum += f64::from(result.appetite);
                threshold_sum += f64::from(result.threshold);
            }
            baseline_mismatch_total += baseline_mismatches;
            let flip_count: u64 = flips.values().sum();
            let details = flips.iter().map(|(key, value)| format!("{key}:{value}"))
                .collect::<Vec<_>>().join(";");
            let total = rows.len() as f64;
            let shoot_rate = counts[0] as f64 * 100.0 / total;
            writeln!(
                writer,
                "{base:.3},{settle},{},{},{},{},{},{},{},{shoot_rate:.2},{:.6},{:.6}",
                rows.len(), counts[0], counts[1], counts[2], flip_count, csv_escape(&details), baseline_mismatches,
                appetite_sum / total, threshold_sum / total,
            ).map_err(|e| e.to_string())?;
            println!(
                "BASE={base:.3} SETTLE_MS={settle} CASES={} SHOOT={} PASS={} HOLD={} FLIPS={} SHOOT_RATE={shoot_rate:.2}%",
                rows.len(), counts[0], counts[1], counts[2], flip_count,
            );
        }
    }
    writer.flush().map_err(|e| e.to_string())?;
    if baseline_mismatch_total > 0 {
        return Err(format!("BASELINE_REPLAY_MISMATCHES={baseline_mismatch_total} at shot_bar_base=0.820 and shot_settle_ms=900000"));
    }
    println!("[PASS] SHARED_RUST_REPORT={output_path}");
    Ok(())
}

fn main() {
    if let Err(error) = run() {
        eprintln!("[FAIL] {error}");
        std::process::exit(2);
    }
}
