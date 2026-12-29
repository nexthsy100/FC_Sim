#!/usr/bin/env python3
"""Build a keyed, non-imputed shot ledger from real FC_Sim match logs.

The ledger joins strike inputs to SaveModel, keeper-handling, block, miss and
shot-fate observations by the engine's shot_id. It never invents missing facts.
"""
from __future__ import annotations

import argparse
import json
import re
from collections import Counter, defaultdict
from pathlib import Path
import tempfile

EVENT_RE = re.compile(
    r"\bSHOT_OUTCOME_(INPUT|SAVE|DEFLECTION|HANDLING|FATE|BLOCK|MISS)\s+(.*)"
)
PAIR_RE = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)=([^\s]+)")


def parse_event(line: str) -> dict | None:
    match = EVENT_RE.search(line)
    if not match:
        return None
    fields = dict(PAIR_RE.findall(match.group(2)))
    shot_id = fields.get("shot_id")
    if not shot_id:
        return None
    return {"event": match.group(1), **fields}


def resolve_goalkeeper_id(keeper_event: dict, fate: dict, inputs: dict) -> str | None:
    # Prefer the keeper who actually handled/saved the shot, then the keeper
    # resolved by the fate event, then the defending keeper recorded at strike.
    # A zero/missing ID remains unknown; it is never fabricated.
    for value in (
        keeper_event.get("goalkeeper"),
        fate.get("goalkeeper"),
        inputs.get("goalkeeper_at_strike"),
    ):
        if value not in {None, "", "0"}:
            return value
    return None


def classify(events: list[dict]) -> str:
    names = {event["event"] for event in events}
    misses = [e for e in events if e["event"] == "MISS"]
    blocks = [e for e in events if e["event"] == "BLOCK"]
    handling = [e for e in events if e["event"] == "HANDLING"]
    fates = [e for e in events if e["event"] == "FATE"]

    if any(e.get("outcome") == "goal" for e in fates):
        return "GOAL"
    if blocks:
        return "BLOCK"
    if misses:
        return "OFF_TARGET"
    if handling:
        disposition = handling[-1].get("result", "").upper()
        if disposition in {"HELD", "SAFE_PARRY", "SPILL"}:
            return "SAVE"
        if disposition == "HOWLER":
            return "GOALKEEPER_ERROR"
    if any(e.get("outcome") == "keeper" for e in fates):
        return "GOALKEEPER_CONTROL_UNCLASSIFIED"
    if any(e.get("outcome") == "out_of_play" for e in fates):
        return "OUT_OF_PLAY_UNCLASSIFIED"
    if "SAVE" in names and any(e.get("result") == "BEATEN" for e in events):
        return "KEEPER_BEATEN_UNRESOLVED"
    return "UNRESOLVED"


def build_ledger(paths: list[Path]) -> dict:
    by_shot: dict[tuple[str, str], list[dict]] = defaultdict(list)
    used_files = []
    for path in paths:
        if not path.is_file():
            continue
        source_file = str(path)
        used_files.append(source_file)
        with path.open("r", encoding="utf-8-sig", errors="replace") as stream:
            for line in stream:
                event = parse_event(line)
                if event is not None:
                    event["source_file"] = source_file
                    by_shot[(source_file, event["shot_id"])].append(event)

    shots = []
    for source_file, shot_id in sorted(by_shot, key=lambda item: (
        item[0],
        tuple(int(part) if part.isdigit() else part for part in item[1].split(":")),
    )):
        events = by_shot[(source_file, shot_id)]
        inputs = next((e for e in events if e["event"] == "INPUT"), {})
        saves = [e for e in events if e["event"] == "SAVE"]
        handling = [e for e in events if e["event"] == "HANDLING"]
        fates = [e for e in events if e["event"] == "FATE"]
        blocks = [e for e in events if e["event"] == "BLOCK"]
        misses = [e for e in events if e["event"] == "MISS"]
        save = saves[-1] if saves else {}
        keeper_event = handling[-1] if handling else save
        fate = fates[-1] if fates else {}
        goalkeeper_id = resolve_goalkeeper_id(keeper_event, fate, inputs)
        block = blocks[-1] if blocks else {}
        miss = misses[-1] if misses else {}

        shots.append({
            "match_key": source_file,
            "source_file": source_file,
            "shot_id": shot_id,
            "shooter_id": inputs.get("shooter") or save.get("shooter") or fate.get("shooter"),
            "goalkeeper_id": goalkeeper_id,
            "blocker_id": block.get("blocker"),
            "minute": inputs.get("minute") or fate.get("minute") or miss.get("minute"),
            "shot_type": inputs.get("shot_type"),
            "actual_result": classify(events),
            "keeper_handling_result": handling[-1].get("result") if handling else None,
            "shot_fate": fate.get("outcome"),
            "save_model_observed": bool(saves),
            "save_model_result": save.get("result"),
            "miss_type": miss.get("miss_type"),
            "observed_events": [event["event"] for event in events],
            "raw_events": events,
        })

    result_counts = Counter(shot["actual_result"] for shot in shots)
    return {
        "schema_version": 1,
        "source_files": used_files,
        "shot_count": len(shots),
        "result_counts": dict(sorted(result_counts.items())),
        "shots": shots,
        "data_policy": {
            "join_key": "shot_id",
            "missing_values": "preserved_as_null",
            "imputation": "none",
            "source": "actual_match_log_events_only",
        },
    }


def self_test() -> None:
    lines = [
        "INFO SHOT_OUTCOME_INPUT shot_id=10:100 shooter=10 minute=12 shot_type=FootOpenPlay",
        "INFO SHOT_OUTCOME_SAVE shot_id=10:100 shooter=10 goalkeeper=90 minute=12 result=CONTACT_SAVE",
        "INFO SHOT_OUTCOME_HANDLING shot_id=10:100 goalkeeper=90 result=HELD",
        "INFO SHOT_OUTCOME_FATE shot_id=10:100 shooter=10 goalkeeper=90 tick=180 minute=12 outcome=keeper",
        "INFO SHOT_OUTCOME_INPUT shot_id=11:110 shooter=11 minute=20 shot_type=Header",
        "INFO SHOT_OUTCOME_FATE shot_id=11:110 shooter=11 goalkeeper=0 tick=250 minute=20 outcome=goal",
        "INFO SHOT_OUTCOME_INPUT shot_id=12:120 shooter=12 minute=30 shot_type=Volley",
        "INFO SHOT_OUTCOME_MISS shot_id=12:120 shooter=12 tick=360 minute=30 result=OFF_TARGET miss_type=WIDE",
        "INFO SHOT_OUTCOME_FATE shot_id=12:120 shooter=12 goalkeeper=0 tick=360 minute=30 outcome=out_of_play",
        "INFO SHOT_OUTCOME_INPUT shot_id=13:130 shooter=13 minute=40 shot_type=FootOpenPlay",
        "INFO SHOT_OUTCOME_BLOCK shot_id=13:130 shooter=13 blocker=91 tick=480 minute=40 result=BLOCK",
        "INFO SHOT_OUTCOME_FATE shot_id=13:130 shooter=13 goalkeeper=0 tick=480 minute=40 outcome=claimed_defence",
        "INFO SHOT_OUTCOME_INPUT shot_id=14:140 shooter=14 minute=50 shot_type=Penalty",
    ]
    by_shot: dict[str, list[dict]] = defaultdict(list)
    for line in lines:
        event = parse_event(line)
        if event:
            by_shot[event["shot_id"]].append(event)
    assert classify(by_shot["10:100"]) == "SAVE"
    assert classify(by_shot["11:110"]) == "GOAL"
    assert classify(by_shot["12:120"]) == "OFF_TARGET"
    assert classify(by_shot["13:130"]) == "BLOCK"
    assert classify([{"event": "MISS"}, {"event": "BLOCK"}]) == "BLOCK"
    assert classify([{"event": "BLOCK"}, {"event": "FATE", "outcome": "goal"}]) == "GOAL"
    assert classify(by_shot["14:140"]) == "UNRESOLVED"
    assert classify([{"event": "SAVE", "result": "BEATEN"}]) == "KEEPER_BEATEN_UNRESOLVED"
    assert resolve_goalkeeper_id({}, {}, {"goalkeeper_at_strike": "92"}) == "92"
    assert resolve_goalkeeper_id({}, {"goalkeeper": "91"}, {"goalkeeper_at_strike": "92"}) == "91"
    assert resolve_goalkeeper_id({"goalkeeper": "90"}, {"goalkeeper": "91"}, {"goalkeeper_at_strike": "92"}) == "90"
    assert resolve_goalkeeper_id({}, {}, {"goalkeeper_at_strike": "0"}) is None
    with tempfile.TemporaryDirectory() as directory:
        first = Path(directory) / "match_1.txt"
        second = Path(directory) / "match_2.txt"
        first.write_text("SHOT_OUTCOME_INPUT shot_id=10:100 shooter=10 minute=12 shot_type=FootOpenPlay\n", encoding="utf-8")
        second.write_text("SHOT_OUTCOME_INPUT shot_id=10:100 shooter=10 minute=12 shot_type=FootOpenPlay\n", encoding="utf-8")
        multi_match = build_ledger([first, second])
        assert multi_match["shot_count"] == 2
        assert len({shot["match_key"] for shot in multi_match["shots"]}) == 2
    print("[PASS] shot events joined by shot_id within each source match log")
    print("[PASS] goalkeeper identity falls back to strike snapshot without overriding actual contact identity")
    print("[PASS] goal/save/off-target/block classified only from explicit events")
    print("[PASS] missing outcomes remain UNRESOLVED; no imputation")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", nargs="*", help="match log files; defaults to Log/*.txt and Log/*.log")
    parser.add_argument("--output", default="Log/shot_outcome_live_shot_ledger.json")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0

    paths = [Path(value) for value in args.input] if args.input else sorted(
        list(Path("Log").glob("*.txt")) + list(Path("Log").glob("*.log"))
    )
    result = build_ledger(paths)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"[INFO] SHOTS={result['shot_count']}")
    for name, count in result["result_counts"].items():
        print(f"[INFO] {name}={count}")
    print(f"[INFO] OUTPUT={output}")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
