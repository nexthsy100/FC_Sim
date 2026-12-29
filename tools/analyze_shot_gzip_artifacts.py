#!/usr/bin/env python3
"""Validate and expand FC_Sim shot-decision gzip artifacts for GitHub Actions."""
from __future__ import annotations

import argparse
import collections
import csv
import gzip
import hashlib
import json
import re
import shutil
from pathlib import Path


ACTIONS = {"SHOOT", "PASS", "HOLD"}


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def expand_gzip(source: Path, destination: Path) -> dict:
    if not source.is_file():
        raise FileNotFoundError(source)
    digest = hashlib.sha256()
    expanded_bytes = 0
    with gzip.open(source, "rb") as src, destination.open("wb") as dst:
        while True:
            block = src.read(1024 * 1024)
            if not block:
                break
            digest.update(block)
            expanded_bytes += len(block)
            dst.write(block)
    return {
        "compressed_path": source.as_posix(),
        "expanded_name": destination.name,
        "compressed_bytes": source.stat().st_size,
        "expanded_bytes": expanded_bytes,
        "compression_saved_pct": round(100.0 * (1.0 - source.stat().st_size / max(1, expanded_bytes)), 3),
        "compressed_sha256": sha256_file(source),
        "expanded_sha256": digest.hexdigest(),
        "gzip_integrity": "PASS",
    }


def norm(value: object) -> str:
    return re.sub(r"[^a-z0-9]", "", str(value).lower())


def find_column(headers: list[str], aliases: set[str]) -> str | None:
    by_norm = {norm(header): header for header in headers}
    for alias in aliases:
        if alias in by_norm:
            return by_norm[alias]
    return None


def classify_action(value: object) -> str | None:
    token = str(value).strip().upper()
    token = token.rsplit(".", 1)[-1]
    return token if token in ACTIONS else None


def analyze_csv(path: Path) -> dict:
    position_counts: dict[tuple, collections.Counter] = collections.defaultdict(collections.Counter)
    player_counts: dict[tuple, collections.Counter] = collections.defaultdict(collections.Counter)
    profile_counts: dict[tuple, collections.Counter] = collections.defaultdict(collections.Counter)
    action_columns: list[str] = []
    row_count = 0
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        headers = reader.fieldnames or []
        if not headers:
            raise ValueError("CSV header is missing")
        profile_col = find_column(headers, {"profile", "profilename", "scenario", "scenarioid", "variant"})
        player_id_col = find_column(headers, {"playerid", "playeruid", "athleteid"})
        player_name_col = find_column(headers, {"playername", "name", "athletename"})
        position_col = find_column(headers, {"position", "positioncode", "playerposition", "pos"})
        sample = []
        for row in reader:
            row_count += 1
            if len(sample) < 1000:
                sample.append(row)
            # Keep processing rows after the sample; aggregation starts below in a second pass.
        for header in headers:
            h = norm(header)
            if any(token in h for token in ("decision", "action", "outcome", "result")):
                hits = sum(1 for row in sample if classify_action(row.get(header, "")))
                if hits:
                    action_columns.append(header)
        # Fallback for unusual column names: detect categorical columns with SHOOT/PASS/HOLD values.
        if not action_columns:
            for header in headers:
                hits = sum(1 for row in sample if classify_action(row.get(header, "")))
                if hits >= max(3, len(sample) // 100):
                    action_columns.append(header)

    # Stream a second time to keep memory bounded and aggregate all detected decisions.
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        for row in reader:
            profile = (row.get(profile_col, "").strip() if profile_col else "") or "unspecified"
            position = (row.get(position_col, "").strip() if position_col else "") or "unspecified"
            player_id = (row.get(player_id_col, "").strip() if player_id_col else "") or "unspecified"
            player_name = (row.get(player_name_col, "").strip() if player_name_col else "") or ""
            for action_col in action_columns:
                action = classify_action(row.get(action_col, ""))
                if action:
                    profile_counts[(profile, action_col)][action] += 1
                    position_counts[(profile, action_col, position)][action] += 1
                    player_counts[(profile, action_col, player_id, player_name, position)][action] += 1

    return {
        "rows": row_count,
        "headers": headers,
        "profile_column": profile_col,
        "player_id_column": player_id_col,
        "player_name_column": player_name_col,
        "position_column": position_col,
        "action_columns": action_columns,
        "profile_counts": profile_counts,
        "position_counts": position_counts,
        "player_counts": player_counts,
    }


def write_aggregates(result: dict, log_dir: Path) -> dict:
    profile_path = log_dir / "shot_gzip_profile_summary.csv"
    position_path = log_dir / "shot_gzip_position_summary.csv"
    player_path = log_dir / "shot_gzip_player_summary.csv"

    def write(path: Path, header: list[str], rows) -> int:
        count = 0
        with path.open("w", encoding="utf-8", newline="") as stream:
            writer = csv.writer(stream)
            writer.writerow(header)
            for row in rows:
                writer.writerow(row)
                count += 1
        return count

    def vals(counter):
        return [counter.get(action, 0) for action in ("SHOOT", "PASS", "HOLD")]

    pc = result["profile_counts"]
    xc = result["position_counts"]
    uc = result["player_counts"]
    profile_rows = ((profile, action_col, sum(counter.values()), *vals(counter))
                    for (profile, action_col), counter in sorted(pc.items()))
    position_rows = ((profile, action_col, position, sum(counter.values()), *vals(counter))
                     for (profile, action_col, position), counter in sorted(xc.items()))
    player_rows = ((profile, action_col, player_id, name, position, sum(counter.values()), *vals(counter))
                   for (profile, action_col, player_id, name, position), counter in sorted(uc.items()))
    return {
        "profile_summary": {"path": str(profile_path), "rows": write(profile_path, ["profile", "action_column", "opportunities", "shoot", "pass", "hold"], profile_rows)},
        "position_summary": {"path": str(position_path), "rows": write(position_path, ["profile", "action_column", "position", "opportunities", "shoot", "pass", "hold"], position_rows)},
        "player_summary": {"path": str(player_path), "rows": write(player_path, ["profile", "action_column", "player_id", "player_name", "position", "opportunities", "shoot", "pass", "hold"], player_rows)},
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--expanded-dir", required=True)
    args = parser.parse_args()
    root = Path(".")
    log_dir = root / "Log"
    expanded_dir = Path(args.expanded_dir)
    expanded_dir.mkdir(parents=True, exist_ok=True)
    log_dir.mkdir(parents=True, exist_ok=True)
    report = {"schema_version": 1, "branch": "generated-by-github-actions", "files": {}}
    try:
        inputs = [
            (log_dir / "shot_player_decision_inputs.jsonl.gz", expanded_dir / "shot_player_decision_inputs.jsonl", "jsonl"),
            (log_dir / "shot_player_decision_opportunities.csv.gz", expanded_dir / "shot_player_decision_opportunities.csv", "csv"),
        ]
        for source, expanded, kind in inputs:
            print(f"[1/4] EXPAND {source}")
            meta = expand_gzip(source, expanded)
            if kind == "jsonl":
                records = 0
                with expanded.open("r", encoding="utf-8") as stream:
                    for line_number, line in enumerate(stream, 1):
                        if not line.strip():
                            continue
                        try:
                            json.loads(line)
                        except json.JSONDecodeError as exc:
                            raise ValueError(f"{expanded.name}:{line_number}: invalid JSON: {exc}") from exc
                        records += 1
                meta["records"] = records
                meta["json_parse"] = "PASS"
            else:
                print("[2/4] PARSE CSV AND AGGREGATE")
                result = analyze_csv(expanded)
                meta["records"] = result["rows"]
                meta["csv_parse"] = "PASS"
                meta["headers"] = result["headers"]
                meta["detected_columns"] = {
                    "profile": result["profile_column"],
                    "player_id": result["player_id_column"],
                    "player_name": result["player_name_column"],
                    "position": result["position_column"],
                    "actions": result["action_columns"],
                }
                meta["action_aggregation"] = "PASS" if result["action_columns"] else "NO_ACTION_COLUMN_DETECTED"
                if result["action_columns"]:
                    report["aggregates"] = write_aggregates(result, log_dir)
            report["files"][source.name] = meta
            print(f"[PASS] {source.name} COMPRESSED={meta['compressed_bytes']} EXPANDED={meta['expanded_bytes']} RECORDS={meta['records']}")
        report["status"] = "PASS"
        report["note"] = "Synthetic opportunity outcomes are not shots per team per match and must not be compared directly with the EPL 12.505 shots/team/match target."
        (log_dir / "shot_gzip_verification.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        with (log_dir / "shot_gzip_file_summary.csv").open("w", encoding="utf-8", newline="") as stream:
            writer = csv.writer(stream)
            writer.writerow(["file", "compressed_bytes", "expanded_bytes", "compression_saved_pct", "records", "compressed_sha256", "expanded_sha256", "integrity"])
            for name, meta in report["files"].items():
                writer.writerow([name, meta["compressed_bytes"], meta["expanded_bytes"], meta["compression_saved_pct"], meta["records"], meta["compressed_sha256"], meta["expanded_sha256"], meta["gzip_integrity"]])
        print("[3/4] WRITE COMPACT LOG SUMMARIES")
        print("[4/4] PASS: gzip CRC, decompression, JSONL parse and CSV parse verified")
        return 0
    except Exception as exc:
        report["status"] = "FAIL"
        report["error"] = f"{type(exc).__name__}: {exc}"
        (log_dir / "shot_gzip_verification.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"[FAIL] {report['error']}")
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
