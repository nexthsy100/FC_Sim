#!/usr/bin/env python3
"""Build a keyed, non-imputed shot ledger from real FC_Sim match logs.

The ledger joins strike inputs to SaveModel, keeper-handling, committed keeper-contact,
block, miss and shot-fate observations by source_file+fixture_id+shot_id. It never invents missing facts.
"""
from __future__ import annotations

import argparse
import json
import re
from collections import Counter, defaultdict
from pathlib import Path
import tempfile

EVENT_RE = re.compile(
    r"\bSHOT_OUTCOME_(INPUT|SAVE|BODY_SAVE|SAVE_SNAPSHOT_MISSING|SAVE_CONTACT_SNAPSHOT_MISSING|HANDLING_SNAPSHOT_MISSING|DEFLECTION_SNAPSHOT_MISSING|DEFLECTION|HANDLING|KEEPER_CONTACT|SAVE_PATH|SAVE_PATH_UNKEYED|CREDIT_KEY_MISSING|FATE|BLOCK|MISS|CREDIT|KEEPER_FACED)\s+(.*)"
)
BLOCK_CREDIT_RE = re.compile(r"\bSHOT_OUTCOME_BLOCK_CREDIT\s+(.*)")
PAIR_RE = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)=([^\s]+)")
FIXTURE_RE = re.compile(r"\[FC_Sim\]\[MatchSetup\]\s+fixture_id=([^\s]+)")
GOAL_EVENT_RE = re.compile(r"\[FC_Sim\]\[ShotGoal\]\s+(.*)")
ENGINE_PLAY_RETURN_RE = re.compile(r"\[FC_Sim\]\[NativeEngineStage\]\s+stage=ENGINE_PLAY_RETURN\s+fixture_id=([^\s]+).*?match_time_ms=(\d+)")
TICK_DURATION_MS = 180.0


def parse_event(line: str) -> dict | None:
    match = EVENT_RE.search(line)
    if not match:
        return None
    fields = dict(PAIR_RE.findall(match.group(2)))
    shot_id = fields.get("shot_id")
    if not shot_id and match.group(1) not in {"SAVE_PATH_UNKEYED", "CREDIT_KEY_MISSING"}:
        return None
    return {"event": match.group(1), **fields}


def parse_goal_event(line: str) -> dict | None:
    match = GOAL_EVENT_RE.search(line)
    if not match:
        return None
    fields = dict(PAIR_RE.findall(match.group(1)))
    if fields.get("scorer_id") in (None, "", "0"):
        return None
    return {
        "event": "OWN_GOAL" if fields.get("own_goal", "").lower() == "true" else "GOAL",
        **fields,
    }


def parse_block_credit(line: str) -> dict | None:
    match = BLOCK_CREDIT_RE.search(line)
    if not match:
        return None
    fields = dict(PAIR_RE.findall(match.group(1)))
    if not fields.get("player"):
        return None
    return {"event": "BLOCK_CREDIT", **fields}


def resolve_goalkeeper_id(save: dict, body_save: dict, handling: dict, contact: dict, fate: dict, inputs: dict) -> str | None:
    # The SaveModel contact identifies the keeper who actually contested the
    # shot. Handling must agree with that identity; strike/fate IDs are fallbacks.
    # A zero/missing ID remains unknown; it is never fabricated.
    for value in (
        save.get("goalkeeper"),
        body_save.get("goalkeeper"),
        handling.get("goalkeeper"),
        contact.get("goalkeeper"),
        fate.get("goalkeeper"),
        inputs.get("goalkeeper_at_strike"),
    ):
        if value not in {None, "", "0"}:
            return value
    return None


def classify(events: list[dict]) -> str:
    names = {event["event"] for event in events}
    credits = [e for e in events if e["event"] == "CREDIT"]
    if any(e.get("outcome") == "GOAL" for e in credits):
        return "GOAL"
    if any(e.get("outcome") == "SAVE" for e in credits):
        return "SAVE"
    if any(e.get("event") == "FATE" and e.get("outcome") == "goal" for e in events):
        return "GOAL"
    body_saves = [e for e in events if e["event"] == "BODY_SAVE"]
    if any(e.get("on_frame") != "false" for e in body_saves):
        return "SAVE"
    misses = [e for e in events if e["event"] == "MISS"]
    blocks = [e for e in events if e["event"] == "BLOCK"]
    handling = [e for e in events if e["event"] == "HANDLING"]
    contacts = [e for e in events if e["event"] == "KEEPER_CONTACT"]
    fates = [e for e in events if e["event"] == "FATE"]

    if blocks:
        return "BLOCK"
    if misses:
        return "OFF_TARGET"
    save_events = [e for e in events if e["event"] == "SAVE"]
    save_results = [e.get("result", "").upper() for e in save_events]
    handling_result = handling[-1].get("result", "").upper() if handling else ""
    contact_result = contacts[-1].get("result", "").upper() if contacts else ""
    if handling_result == "HOWLER" or contact_result == "LOST":
        return "GOALKEEPER_ERROR"
    # A keeper can touch a shot that was already travelling wide or over.
    # That contact is not a save: only explicit on-frame evidence can turn a
    # SaveModel contact into a credited save. Preserve legacy logs that lack
    # this field, but never override an observed on_frame=false.
    if any(e.get("on_frame") == "false" for e in save_events + body_saves):
        return "OFF_TARGET"
    if "CONTACT_SAVE" in save_results:
        return "SAVE"
    # A keeper's catch/punch/contact is not itself proof of a save: he can
    # collect an off-frame shot. A credited SAVE or explicit on-frame save
    # observation above is required for SAVE classification.
    fate_outcomes = {e.get("outcome") for e in fates}
    # These are explicit terminal outcomes, not missing classifications.
    # Keep goalkeeper possession separate from a credited save: control alone
    # does not prove the shot was on frame and must not inflate SOT/save stats.
    if "out_of_play" in fate_outcomes:
        return "OUT_OF_PLAY"
    if "keeper" in fate_outcomes:
        return "GOALKEEPER_CONTROL"
    # A contact/handling event without terminal FATE is only an intermediate
    # observation (e.g. a parry that remains live), so it stays unresolved.
    # These are explicit terminal possession/flight states, not missing data.
    # Keep them distinct from SAVE/BLOCK/OFF_TARGET: a defending outfielder
    # claiming the ball is not evidence of a goalkeeper save or a physical block.
    if "claimed_defence" in fate_outcomes:
        return "DEFENCE_CLAIM"
    if "claimed_attack" in fate_outcomes:
        return "ATTACK_CLAIM"
    if "stopped" in fate_outcomes:
        return "SHOT_STOPPED"
    if "timed_out" in fate_outcomes:
        return "SHOT_TIMEOUT"
    if "superseded" in fate_outcomes:
        return "SHOT_SUPERSEDED"
    if "SAVE" in names and any(e.get("result") == "BEATEN" for e in events):
        return "KEEPER_BEATEN_UNRESOLVED"
    return "UNRESOLVED"


def keeper_action(result: str | None) -> str | None:
    return {
        "HELD": "CATCH",
        "CATCH": "CATCH",
        "SCOOP": "CATCH",
        "PUNCH": "PUNCH",
        "SAFE_PARRY": "PARRY",
        "PARRY": "PARRY",
        "TIP": "TIP",
        "BLOCK": "BLOCK",
        "SPILL": "SPILL",
        "DROP": "DROP",
        "LOST": "LOST",
        "HOWLER": "HOWLER",
    }.get((result or "").upper())


def keeper_actions_consistent(handling_result: str | None, contact_result: str | None) -> bool:
    handling_action = keeper_action(handling_result)
    contact_action = keeper_action(contact_result)
    if not handling_action or not contact_action:
        return True
    # Handling records the outcome of the keeper's hands model, while
    # Keeper Contact records the committed physical touch. A safe parry
    # may be implemented as a fingertip TIP; these are compatible labels.
    if {handling_action, contact_action} == {"PARRY", "TIP"}:
        return True
    return handling_action == contact_action


def keeper_contact_observed_after_handling(events: list[dict]) -> bool:
    handling_positions = [
        index for index, event in enumerate(events) if event.get("event") == "HANDLING"
    ]
    contact_positions = [
        index for index, event in enumerate(events) if event.get("event") == "KEEPER_CONTACT"
    ]
    # A committed contact must occur after the final handling decision. A
    # contact logged earlier in the shot lifecycle is not evidence for a
    # later handling result.
    return not handling_positions or (
        bool(contact_positions) and max(contact_positions) > max(handling_positions)
    )


def shot_is_on_target(shot: dict) -> bool:
    events = shot.get("raw_events", [])
    # A terminal outfield block overrides an earlier keeper "BEATEN" /
    # on-frame observation. That observation describes an intermediate
    # trajectory, not a completed save or shot on target.
    if shot.get("actual_result") == "BLOCK" or any(
        event.get("event") == "BLOCK" for event in events
    ):
        return False
    credits = [event for event in events if event.get("event") == "CREDIT"]
    if credits:
        return any(event.get("outcome") in {"GOAL", "SAVE"} for event in credits)
    if any(
        event.get("event") == "FATE" and event.get("outcome") == "goal"
        for event in events
    ):
        return True
    save_events = [event for event in events if event.get("event") == "SAVE"]
    if save_events:
        if save_events[-1].get("on_frame") in {"true", "false"}:
            return save_events[-1].get("on_frame") == "true"
        if save_events[-1].get("result", "").upper() == "CONTACT_SAVE":
            return True
    body_saves = [event for event in events if event.get("event") == "BODY_SAVE"]
    if body_saves:
        if any(event.get("on_frame") == "false" for event in body_saves):
            return False
        return True
    # A keeper collecting the ball proves control, not that the shot was
    # on target. Only explicit goal/save credit or an explicit save event
    # can establish this statistic; never infer it from contact alone.
    return False


def build_player_outcome_statistics(shots: list[dict]) -> dict:
    stats: dict[str, Counter] = defaultdict(Counter)
    for shot in shots:
        shooter = shot.get("shooter_id")
        keeper = shot.get("goalkeeper_id")
        on_target = shot_is_on_target(shot)
        credits = [event for event in shot.get("raw_events", []) if event.get("event") == "CREDIT"]
        faced_events = [event for event in shot.get("raw_events", []) if event.get("event") == "KEEPER_FACED"]
        if shooter not in (None, "", "0"):
            stats[str(shooter)]["shots_total"] += int("INPUT" in shot["observed_events"])
            if not credits:
                stats[str(shooter)]["shots_on_target"] += int(on_target)
                stats[str(shooter)]["goals"] += int(shot["actual_result"] == "GOAL")
            stats[str(shooter)]["off_target"] += int(shot["actual_result"] == "OFF_TARGET")
            stats[str(shooter)]["shots_blocked"] += int(shot["actual_result"] == "BLOCK")
        # Explicit credit events are the authoritative source for SOT,
        # goals, saves and keeper-facing counts. Keep legacy inference only
        # for historical logs that predate the credit bridge.
        if credits:
            for credit in credits:
                credit_shooter = credit.get("shooter")
                credit_keeper = credit.get("goalkeeper")
                if credit.get("outcome") == "GOAL" and credit_shooter not in (None, "", "0"):
                    stats[str(credit_shooter)]["shots_on_target"] += 1
                    stats[str(credit_shooter)]["goals"] += 1
                elif credit.get("outcome") == "SAVE":
                    if credit_shooter not in (None, "", "0"):
                        stats[str(credit_shooter)]["shots_on_target"] += 1
                    if credit_keeper not in (None, "", "0"):
                        stats[str(credit_keeper)]["shots_faced"] += 1
                        stats[str(credit_keeper)]["saves"] += 1
        elif keeper not in (None, "", "0"):
            stats[str(keeper)]["shots_faced"] += int(on_target)
            stats[str(keeper)]["saves"] += int(shot["actual_result"] == "SAVE")
        for faced in faced_events:
            faced_keeper = faced.get("goalkeeper")
            if faced_keeper not in (None, "", "0"):
                stats[str(faced_keeper)]["shots_faced"] += 1
        if keeper not in (None, "", "0"):
            action = shot.get("keeper_action")
            if action:
                stats[str(keeper)][action.lower()] += 1
            stats[str(keeper)]["goalkeeper_errors"] += int(action in {"HOWLER", "LOST"})
    return {player_id: dict(sorted(counter.items())) for player_id, counter in sorted(stats.items())}


def build_player_outcome_statistics_by_fixture(shots: list[dict]) -> dict:
    grouped: dict[str, list[dict]] = defaultdict(list)
    for shot in shots:
        grouped[str(shot.get("fixture_id") or "UNKNOWN_FIXTURE")].append(shot)
    return {
        fixture_id: build_player_outcome_statistics(fixture_shots)
        for fixture_id, fixture_shots in sorted(grouped.items())
    }

def build_ledger(paths: list[Path]) -> dict:
    by_shot: dict[tuple[str, str, str], list[dict]] = defaultdict(list)
    player_blocks_by_fixture: dict[str, Counter] = defaultdict(Counter)
    goal_events_by_fixture: dict[str, list[dict]] = defaultdict(list)
    used_files = []
    unkeyed_save_path_diagnostics = []
    unkeyed_credit_diagnostics = []
    unkeyed_fate_diagnostics = []
    non_shot_keeper_faced_diagnostics = []
    match_end_ticks: dict[tuple[str, str], int] = {}
    for path in paths:
        if not path.is_file():
            continue
        source_file = str(path)
        used_files.append(source_file)
        current_fixture_id = None
        with path.open("r", encoding="utf-8-sig", errors="replace") as stream:
            for line in stream:
                fixture_match = FIXTURE_RE.search(line)
                if fixture_match:
                    current_fixture_id = fixture_match.group(1)
                engine_return = ENGINE_PLAY_RETURN_RE.search(line)
                if engine_return:
                    returned_fixture = engine_return.group(1)
                    match_time_ms = int(engine_return.group(2))
                    match_end_ticks[(source_file, returned_fixture)] = round(match_time_ms / TICK_DURATION_MS)
                goal_event = parse_goal_event(line)
                if goal_event is not None:
                    goal_event["source_file"] = source_file
                    goal_event["fixture_id"] = current_fixture_id
                    goal_events_by_fixture[str(current_fixture_id or "UNKNOWN_FIXTURE")].append(goal_event)
                block_credit = parse_block_credit(line)
                if block_credit is not None:
                    block_credit["source_file"] = source_file
                    block_credit["fixture_id"] = current_fixture_id
                    player_blocks_by_fixture[str(current_fixture_id or "UNKNOWN_FIXTURE")][str(block_credit["player"])] += 1
                event = parse_event(line)
                if event is not None:
                    event["source_file"] = source_file
                    event["fixture_id"] = current_fixture_id
                    if event["event"] == "FATE" and event.get("shot_id") in (None, "", "0:0"):
                        unkeyed_fate_diagnostics.append(event)
                        continue
                    if not event.get("shot_id"):
                        if event["event"] == "SAVE_PATH_UNKEYED":
                            unkeyed_save_path_diagnostics.append(event)
                        elif event["event"] == "CREDIT_KEY_MISSING":
                            unkeyed_credit_diagnostics.append(event)
                        continue
                    by_shot[(source_file, current_fixture_id or "", event["shot_id"])].append(event)

    shots = []
    for source_file, fixture_id, shot_id in sorted(by_shot, key=lambda item: (
        item[0], item[1],
        tuple(int(part) if part.isdigit() else part for part in item[2].split(":")),
    )):
        events = by_shot[(source_file, fixture_id, shot_id)]
        # FATE and KEEPER_FACED are lifecycle/stat observations, not proof
        # that a shot occurred. In particular, the idle-ball 0:0 keeper-faced
        # marker with shooter=0 is diagnostic noise, not a real shot.
        if not any(event["event"] not in {"FATE", "KEEPER_FACED"} for event in events):
            non_shot_keeper_faced_diagnostics.extend(
                event for event in events if event["event"] == "KEEPER_FACED"
            )
            continue
        inputs = next((e for e in events if e["event"] == "INPUT"), {})
        saves = [e for e in events if e["event"] == "SAVE"]
        body_saves = [e for e in events if e["event"] == "BODY_SAVE"]
        deflections = [e for e in events if e["event"] == "DEFLECTION"]
        handling = [e for e in events if e["event"] == "HANDLING"]
        contacts = [e for e in events if e["event"] == "KEEPER_CONTACT"]
        save_path_events = [e for e in events if e["event"] == "SAVE_PATH"]
        credits = [e for e in events if e["event"] == "CREDIT"]
        keeper_faced = [e for e in events if e["event"] == "KEEPER_FACED"]
        fates = [e for e in events if e["event"] == "FATE"]
        blocks = [e for e in events if e["event"] == "BLOCK"]
        misses = [e for e in events if e["event"] == "MISS"]
        save = saves[-1] if saves else {}
        body_save = body_saves[-1] if body_saves else {}
        deflection = deflections[-1] if deflections else {}
        handling_event = handling[-1] if handling else {}
        contact_event = contacts[-1] if contacts else {}
        fate = fates[-1] if fates else {}
        goalkeeper_id = resolve_goalkeeper_id(save, body_save, handling_event, contact_event, fate, inputs)
        if not goalkeeper_id:
            goalkeeper_id = next((e.get("goalkeeper") for e in reversed(credits + keeper_faced)
                                  if e.get("goalkeeper") not in (None, "", "0")), None)
        save_goalkeeper_id = save.get("goalkeeper") or None
        body_save_goalkeeper_id = body_save.get("goalkeeper") or None
        handling_goalkeeper_id = handling_event.get("goalkeeper") or None
        contact_goalkeeper_id = contact_event.get("goalkeeper") or None
        strike_goalkeeper_id = inputs.get("goalkeeper_at_strike")
        fate_goalkeeper_id = fate.get("goalkeeper") or None
        credit_goalkeeper_ids = [
            event.get("goalkeeper") for event in credits
            if event.get("goalkeeper") not in (None, "", "0")
        ]
        faced_goalkeeper_ids = [
            event.get("goalkeeper") for event in keeper_faced
            if event.get("goalkeeper") not in (None, "", "0")
        ]
        actual_keeper_ids = {
            value for value in (
                save_goalkeeper_id, body_save_goalkeeper_id, handling_goalkeeper_id,
                contact_goalkeeper_id, fate_goalkeeper_id, strike_goalkeeper_id,
                *credit_goalkeeper_ids, *faced_goalkeeper_ids,
            ) if value not in (None, "", "0")
        }
        actual_result = classify(events)
        if fate.get("outcome"):
            terminal_state = str(fate["outcome"]).upper()
            terminal_state_source = "SHOT_OUTCOME_FATE"
        elif actual_result == "UNRESOLVED":
            strike_tick = inputs.get("event_tick")
            try:
                strike_tick = int(strike_tick)
            except (TypeError, ValueError):
                strike_tick = None
            match_end_tick = match_end_ticks.get((source_file, fixture_id))
            if strike_tick is not None and match_end_tick is not None and 0 <= match_end_tick - strike_tick <= 5:
                terminal_state = "MATCH_END_IN_FLIGHT"
                terminal_state_source = "ENGINE_PLAY_RETURN_BOUNDARY"
            else:
                terminal_state = "NO_TERMINAL_EVENT"
                terminal_state_source = "MISSING_EVENT"
        else:
            terminal_state = None
            terminal_state_source = None
        unresolved_reason = None
        if actual_result == "UNRESOLVED":
            unresolved_reason = {
                "CLAIMED_DEFENCE": "DEFENDING_TEAM_RECOVERED_BUT_SHOT_OUTCOME_NOT_PROVEN",
                "CLAIMED_ATTACK": "ATTACKING_TEAM_RECOVERED_BUT_SHOT_OUTCOME_NOT_PROVEN",
                "MATCH_END_IN_FLIGHT": "MATCH_ENDED_BEFORE_SHOT_TERMINAL_EVENT",
                "NO_TERMINAL_EVENT": "NO_KEYED_TERMINAL_EVENT_OBSERVED",
            }.get(terminal_state, "TERMINAL_STATE_DOES_NOT_PROVE_SHOT_OUTCOME")
        goalkeeper_required = actual_result in {
            "GOAL", "SAVE", "GOALKEEPER_CONTROL",
        }
        identity_consistent = len(actual_keeper_ids) <= 1 and (
            not goalkeeper_required or bool(actual_keeper_ids)
        )
        handling_action = keeper_action(handling_event.get("result"))
        contact_action = keeper_action(contact_event.get("result"))
        keeper_contact_missing_after_handling = not keeper_contact_observed_after_handling(events)
        keeper_action_consistent = (
            keeper_actions_consistent(
                handling_event.get("result"), contact_event.get("result")
            )
            and not keeper_contact_missing_after_handling
        )
        block = blocks[-1] if blocks else {}
        miss = misses[-1] if misses else {}

        shooter_identity_observations = [
            ("INPUT", inputs.get("shooter")),
            ("SAVE", save.get("shooter")),
            ("BODY_SAVE", body_save.get("shooter")),
            ("FATE", fate.get("shooter")),
            ("CREDIT", next((event.get("shooter") for event in credits
                             if event.get("shooter") not in (None, "", "0")), None)),
        ]
        shooter_identity_source, shooter_id = next(
            ((source, value) for source, value in shooter_identity_observations
             if value not in (None, "", "0")),
            (None, None),
        )
        shots.append({
            "match_key": f"{source_file}::{fixture_id or 'UNKNOWN_FIXTURE'}",
            "source_file": source_file,
            "fixture_id": fixture_id or None,
            "shot_id": shot_id,
            "shooter_id": shooter_id,
            "shooter_identity_source": shooter_identity_source,
            "goalkeeper_id": goalkeeper_id,
            "goalkeeper_id_at_strike": strike_goalkeeper_id,
            "save_goalkeeper_id": save_goalkeeper_id,
            "body_save_goalkeeper_id": body_save_goalkeeper_id,
            "body_save_observed": bool(body_saves),
            "save_path": (save_path_events[-1].get("path") if save_path_events else ("SAVEMODEL+KEEPER_BODY" if saves and body_saves else ("SAVEMODEL+DEFLECTION" if saves and deflections else ("SAVEMODEL" if saves else ("KEEPER_BODY" if body_saves else None))))),
            "save_path_observed": bool(save_path_events),
            "save_path_event": save_path_events[-1] if save_path_events else None,
            "deflection_observed": bool(deflections),
            "deflection_result": deflection.get("result"),
            "deflection_probability": deflection.get("probability"),
            "deflection_roll": deflection.get("roll"),
            "handling_goalkeeper_id": handling_goalkeeper_id,
            "contact_goalkeeper_id": contact_goalkeeper_id,
            "fate_goalkeeper_id": fate_goalkeeper_id,
            "credit_goalkeeper_ids": credit_goalkeeper_ids,
            "goalkeeper_faced_credit_ids": faced_goalkeeper_ids,
            "goalkeeper_identity_consistent": identity_consistent,
            "keeper_action_consistent": keeper_action_consistent,
            "keeper_contact_missing_after_handling": keeper_contact_missing_after_handling,
            "blocker_id": block.get("blocker"),
            "minute": inputs.get("minute") or fate.get("minute") or miss.get("minute"),
            "shot_type": inputs.get("shot_type"),
            "actual_result": actual_result,
            "terminal_state": terminal_state,
            "terminal_state_source": terminal_state_source,
            "unresolved_reason": unresolved_reason,
            "keeper_handling_result": handling_event.get("result"),
            "keeper_contact_result": contact_event.get("result"),
            "keeper_handling_action": handling_action,
            "keeper_contact_action": contact_action,
            "keeper_action": contact_action or handling_action,
            "shot_fate": fate.get("outcome"),
            "keeper_contact_observed": bool(contacts),
            "save_model_observed": bool(saves),
            "save_model_result": save.get("result"),
            "miss_type": miss.get("miss_type"),
            "observed_events": [event["event"] for event in events],
            "raw_events": events,
        })

    result_counts = Counter(shot["actual_result"] for shot in shots)
    player_stats_by_fixture = build_player_outcome_statistics_by_fixture(shots)
    own_goal_counts = Counter()
    for goal in (event for events in goal_events_by_fixture.values() for event in events):
        fixture_id = str(goal.get("fixture_id") or "UNKNOWN_FIXTURE")
        scorer_id = str(goal["scorer_id"])
        if goal["event"] == "OWN_GOAL":
            own_goal_counts[fixture_id] += 1
            scorer_stats = player_stats_by_fixture.setdefault(fixture_id, {}).setdefault(scorer_id, {})
            scorer_stats["own_goals"] = scorer_stats.get("own_goals", 0) + 1
    for fixture_id, block_counts in player_blocks_by_fixture.items():
        fixture_stats = player_stats_by_fixture.setdefault(fixture_id, {})
        for player_id, count in block_counts.items():
            player_stats = fixture_stats.setdefault(player_id, {})
            player_stats["blocks"] = count
    # Unkeyed KEEPER_FACED records are not shot rows because they have no
    # trustworthy shot/shooter identity. They are nevertheless explicit
    # goalkeeper-facing stat credits and must remain in the keeper audit.
    for event in non_shot_keeper_faced_diagnostics:
        fixture_id = str(event.get("fixture_id") or "UNKNOWN_FIXTURE")
        keeper_id = event.get("goalkeeper")
        if keeper_id not in (None, "", "0"):
            fixture_stats = player_stats_by_fixture.setdefault(fixture_id, {})
            keeper_stats = fixture_stats.setdefault(str(keeper_id), {})
            keeper_stats["shots_faced"] = keeper_stats.get("shots_faced", 0) + 1

    player_stats_all = build_player_outcome_statistics(shots)
    for event in non_shot_keeper_faced_diagnostics:
        keeper_id = event.get("goalkeeper")
        if keeper_id not in (None, "", "0"):
            keeper_stats = player_stats_all.setdefault(str(keeper_id), {})
            keeper_stats["shots_faced"] = keeper_stats.get("shots_faced", 0) + 1

    all_block_counts: Counter = Counter()
    for block_counts in player_blocks_by_fixture.values():
        all_block_counts.update(block_counts)
    for player_id, count in all_block_counts.items():
        player_stats_all.setdefault(player_id, {})["blocks"] = count
    return {
        "schema_version": 1,
        "source_files": used_files,
        "shot_count": len(shots),
        "result_counts": dict(sorted(result_counts.items())),
        "shots": shots,
        "goal_events": [event for fixture_id in sorted(goal_events_by_fixture) for event in goal_events_by_fixture[fixture_id]],
        "goal_event_counts": {
            "GOAL": sum(event["event"] == "GOAL" for events in goal_events_by_fixture.values() for event in events),
            "OWN_GOAL": sum(event["event"] == "OWN_GOAL" for events in goal_events_by_fixture.values() for event in events),
        },
        "own_goal_counts_by_fixture": dict(sorted(own_goal_counts.items())),
        "unkeyed_save_path_diagnostics": unkeyed_save_path_diagnostics,
        "unkeyed_credit_diagnostics": unkeyed_credit_diagnostics,
        "unkeyed_fate_diagnostics": unkeyed_fate_diagnostics,
        "non_shot_keeper_faced_diagnostics": non_shot_keeper_faced_diagnostics,
        "player_outcome_statistics": player_stats_all,
        "player_outcome_statistics_by_fixture": player_stats_by_fixture,
        "player_block_credit_counts_by_fixture": {
            fixture_id: dict(sorted(counts.items()))
            for fixture_id, counts in sorted(player_blocks_by_fixture.items())
        },
        "data_policy": {
            "join_key": "source_file+fixture_id+shot_id",
            "fixture_id_source": "[FC_Sim][MatchSetup] fixture_id marker in the original match log",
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
        "INFO SHOT_OUTCOME_CREDIT shot_id=11:110 shooter=11 goalkeeper=90 outcome=GOAL source=GOAL_STAT_CREDIT",
        "INFO SHOT_OUTCOME_KEEPER_FACED shot_id=11:110 shooter=11 goalkeeper=90 outcome=GOAL_CONCEDED",
        "INFO SHOT_OUTCOME_BLOCK_CREDIT player=91 tick=480 x=2.0 y=3.0",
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
    assert classify([{"event": "CREDIT", "outcome": "GOAL"}]) == "GOAL"
    assert classify([{"event": "CREDIT", "outcome": "SAVE"}]) == "SAVE"
    assert classify([{"event": "BODY_SAVE", "result": "BODY_CONTACT_SAVE"}]) == "SAVE"
    assert shot_is_on_target({"raw_events": [{"event": "BODY_SAVE", "result": "BODY_CONTACT_SAVE"}]})
    assert not shot_is_on_target({"raw_events": [{"event": "BODY_SAVE", "result": "BODY_CONTACT_SAVE", "on_frame": "false"}]})
    assert classify([{"event": "BODY_SAVE", "result": "BODY_CONTACT_SAVE", "on_frame": "false"}]) == "OFF_TARGET"
    assert classify([
        {"event": "BODY_SAVE", "result": "BODY_CONTACT_SAVE"},
        {"event": "FATE", "outcome": "goal"},
    ]) == "GOAL"
    assert parse_block_credit("INFO SHOT_OUTCOME_BLOCK_CREDIT player=91 tick=480 x=2 y=3")["player"] == "91"
    own_goal_event = parse_goal_event("[FC_Sim][ShotGoal] tick=13686 goal_side=Home scorer_id=518273720 own_goal=true last_shot_shooter_id=0 last_shot_tick=0 last_touch_player_id=518273720 last_touch_tick=13580")
    assert own_goal_event["event"] == "OWN_GOAL" and own_goal_event["scorer_id"] == "518273720"
    assert parse_goal_event("[FC_Sim][ShotGoal] tick=10 goal_side=Away scorer_id=10 own_goal=false")["event"] == "GOAL"
    assert classify(by_shot["12:120"]) == "OFF_TARGET"
    assert classify([{"event": "INPUT"}, {"event": "FATE", "outcome": "out_of_play"}]) == "OUT_OF_PLAY"
    assert classify([{"event": "INPUT"}, {"event": "KEEPER_CONTACT", "result": "SCOOP"}, {"event": "FATE", "outcome": "out_of_play"}]) == "OUT_OF_PLAY"
    assert classify([{"event": "INPUT"}, {"event": "KEEPER_CONTACT", "result": "SCOOP"}, {"event": "FATE", "outcome": "keeper"}]) == "GOALKEEPER_CONTROL"
    assert classify(by_shot["13:130"]) == "BLOCK"
    assert classify([{"event": "MISS"}, {"event": "BLOCK"}]) == "BLOCK"
    # Regression: an early SaveModel BEATEN/on-frame snapshot followed by
    # keeper contact MISS and a terminal outfield BLOCK is not a save/SOT.
    blocked_after_keeper_snapshot = {
        "shooter_id": "4139838067", "goalkeeper_id": "2570560395",
        "actual_result": "BLOCK", "observed_events": ["INPUT", "SAVE", "BLOCK"],
        "raw_events": [
            {"event": "INPUT"},
            {"event": "SAVE", "result": "BEATEN", "on_frame": "true"},
            {"event": "KEEPER_CONTACT", "result": "MISS"},
            {"event": "BLOCK", "result": "BLOCK"},
            {"event": "FATE", "outcome": "claimed_attack"},
        ],
        "keeper_action": None,
    }
    assert not shot_is_on_target(blocked_after_keeper_snapshot)
    blocked_stats = build_player_outcome_statistics([blocked_after_keeper_snapshot])
    assert blocked_stats["4139838067"]["shots_total"] == 1
    assert blocked_stats["4139838067"].get("shots_on_target", 0) == 0
    assert blocked_stats["2570560395"].get("shots_faced", 0) == 0
    assert blocked_stats["4139838067"]["shots_blocked"] == 1
    assert classify([{"event": "BLOCK"}, {"event": "FATE", "outcome": "goal"}]) == "GOAL"
    assert classify([{"event": "INPUT"}, {"event": "FATE", "outcome": "claimed_defence"}]) == "DEFENCE_CLAIM"
    assert classify([
        {"event": "INPUT"},
        {"event": "KEEPER_CONTACT", "result": "MISS"},
        {"event": "FATE", "outcome": "claimed_defence"},
    ]) == "DEFENCE_CLAIM"
    assert classify([{"event": "INPUT"}, {"event": "FATE", "outcome": "claimed_attack"}]) == "ATTACK_CLAIM"
    assert classify([{"event": "INPUT"}, {"event": "FATE", "outcome": "stopped"}]) == "SHOT_STOPPED"
    assert classify([{"event": "INPUT"}, {"event": "FATE", "outcome": "timed_out"}]) == "SHOT_TIMEOUT"
    assert classify(by_shot["14:140"]) == "UNRESOLVED"
    assert classify([{"event": "SAVE", "result": "BEATEN"}]) == "KEEPER_BEATEN_UNRESOLVED"
    assert resolve_goalkeeper_id({}, {}, {}, {}, {}, {"goalkeeper_at_strike": "92"}) == "92"
    assert resolve_goalkeeper_id({}, {}, {"goalkeeper": "91"}, {}, {}, {"goalkeeper_at_strike": "92"}) == "91"
    assert resolve_goalkeeper_id({"goalkeeper": "90"}, {}, {"goalkeeper": "91"}, {}, {}, {"goalkeeper_at_strike": "92"}) == "90"
    assert resolve_goalkeeper_id({}, {"goalkeeper": "94"}, {}, {}, {}, {"goalkeeper_at_strike": "92"}) == "94"
    assert resolve_goalkeeper_id({}, {}, {}, {"goalkeeper": "93"}, {}, {"goalkeeper_at_strike": "92"}) == "93"
    assert resolve_goalkeeper_id({}, {}, {}, {}, {}, {"goalkeeper_at_strike": "0"}) is None
    assert keeper_action("HELD") == "CATCH"
    assert keeper_action("PUNCH") == "PUNCH"
    assert keeper_action("SAFE_PARRY") == "PARRY"
    assert keeper_actions_consistent("HELD", "CATCH")
    assert not keeper_actions_consistent("HELD", "DROP")
    assert keeper_actions_consistent("SAFE_PARRY", "PARRY")
    assert keeper_actions_consistent("SAFE_PARRY", "TIP")
    assert keeper_actions_consistent("TIP", "SAFE_PARRY")
    assert not keeper_actions_consistent("SAFE_PARRY", "DROP")
    assert keeper_contact_observed_after_handling([])
    assert not keeper_contact_observed_after_handling([{"event": "HANDLING"}])
    assert keeper_contact_observed_after_handling([
        {"event": "HANDLING"}, {"event": "KEEPER_CONTACT"},
    ])
    assert not keeper_contact_observed_after_handling([
        {"event": "KEEPER_CONTACT"}, {"event": "HANDLING"},
    ])
    assert classify([{"event": "KEEPER_CONTACT", "result": "PUNCH"}]) == "UNRESOLVED"
    # Keeper control without an explicit on-frame/save credit must not inflate
    # shooter shots-on-target or goalkeeper saves/shots-faced.
    uncredited_keeper_control = {
        "shooter_id": "10", "goalkeeper_id": "90", "actual_result": "GOALKEEPER_CONTROL",
        "observed_events": ["INPUT", "KEEPER_CONTACT", "FATE"],
        "raw_events": [
            {"event": "INPUT"},
            {"event": "KEEPER_CONTACT", "result": "SCOOP"},
            {"event": "FATE", "outcome": "keeper"},
        ],
        "keeper_action": "CATCH",
    }
    assert not shot_is_on_target(uncredited_keeper_control)
    control_stats = build_player_outcome_statistics([uncredited_keeper_control])
    assert control_stats["10"]["shots_total"] == 1
    assert control_stats["10"].get("shots_on_target", 0) == 0
    assert control_stats["90"].get("saves", 0) == 0
    assert control_stats["90"].get("shots_faced", 0) == 0
    assert control_stats["90"]["catch"] == 1
    assert classify([{"event": "SAVE", "result": "CONTACT_SAVE"}]) == "SAVE"
    assert shot_is_on_target({"raw_events": [{"event": "SAVE", "result": "CONTACT_SAVE"}]})
    assert classify([
        {"event": "SAVE", "result": "CONTACT_SAVE", "on_frame": "false"},
        {"event": "KEEPER_CONTACT", "result": "SCOOP"},
    ]) == "OFF_TARGET"
    assert classify([
        {"event": "SAVE", "result": "CONTACT_SAVE", "on_frame": "true"},
        {"event": "KEEPER_CONTACT", "result": "SCOOP"},
    ]) == "SAVE"
    assert classify([
        {"event": "SAVE", "result": "CONTACT_SAVE"},
        {"event": "HANDLING", "result": "HOWLER"},
    ]) == "GOALKEEPER_ERROR"
    assert classify([
        {"event": "SAVE", "result": "CONTACT_SAVE"},
        {"event": "KEEPER_CONTACT", "result": "DROP"},
    ]) == "SAVE"
    sample_player_stats = build_player_outcome_statistics([
        {"shooter_id": "10", "goalkeeper_id": "90", "blocker_id": None,
         "actual_result": "GOAL", "observed_events": ["INPUT"],
         "raw_events": [{"event": "INPUT"}, {"event": "FATE", "outcome": "goal"}],
         "keeper_action": None},
        {"shooter_id": "11", "goalkeeper_id": "90", "blocker_id": None,
         "actual_result": "SAVE", "observed_events": ["INPUT", "SAVE", "KEEPER_CONTACT"],
         "raw_events": [{"event": "INPUT"}, {"event": "SAVE", "on_frame": "true"}],
         "keeper_action": "PUNCH"},
    ])
    assert sample_player_stats["10"]["goals"] == 1
    assert sample_player_stats["10"]["shots_on_target"] == 1
    assert sample_player_stats["90"]["shots_faced"] == 2
    assert sample_player_stats["90"]["saves"] == 1
    assert sample_player_stats["90"]["punch"] == 1
    explicit_credit_stats = build_player_outcome_statistics([{
        "shooter_id": "11", "goalkeeper_id": "90",
        "actual_result": "GOAL", "observed_events": ["INPUT"],
        "raw_events": [
            {"event": "INPUT"},
            {"event": "CREDIT", "outcome": "GOAL", "shooter": "11", "goalkeeper": "0"},
            {"event": "KEEPER_FACED", "outcome": "GOAL_CONCEDED", "goalkeeper": "90"},
        ],
        "keeper_action": None,
    }])
    assert explicit_credit_stats["11"]["shots_on_target"] == 1
    assert explicit_credit_stats["11"]["goals"] == 1
    assert explicit_credit_stats["90"]["shots_faced"] == 1
    with tempfile.TemporaryDirectory() as directory:
        first = Path(directory) / "match_1.txt"
        second = Path(directory) / "match_2.txt"
        first.write_text(
            "[FC_Sim][MatchSetup] fixture_id=fixture-1\n"
            "SHOT_OUTCOME_INPUT shot_id=10:100 shooter=10 minute=12 shot_type=FootOpenPlay\n"
            "SHOT_OUTCOME_CREDIT shot_id=10:100 shooter=10 goalkeeper=0 outcome=GOAL source=GOAL_STAT_CREDIT\n"
            "SHOT_OUTCOME_KEEPER_FACED shot_id=10:100 shooter=10 goalkeeper=90 outcome=GOAL_CONCEDED\n"
            "SHOT_OUTCOME_BLOCK_CREDIT player=91 tick=120 x=2 y=3\n"
            "[FC_Sim][MatchSetup] fixture_id=fixture-2\n"
            "SHOT_OUTCOME_INPUT shot_id=10:100 shooter=10 minute=12 shot_type=FootOpenPlay\n"
            "SHOT_OUTCOME_CREDIT shot_id=10:100 shooter=10 goalkeeper=0 outcome=GOAL source=GOAL_STAT_CREDIT\n",
            encoding="utf-8",
        )
        second.write_text(
            "[FC_Sim][MatchSetup] fixture_id=fixture-own-goal\n"
            "[FC_Sim][ShotGoal] tick=13686 goal_side=Home scorer_id=518273720 own_goal=true last_shot_shooter_id=0 last_shot_tick=0 last_touch_player_id=518273720 last_touch_tick=13580\n",
            encoding="utf-8",
        )
        multi_match = build_ledger([first, second])
        assert multi_match["shot_count"] == 2
        assert len({shot["match_key"] for shot in multi_match["shots"]}) == 2
        assert {shot["fixture_id"] for shot in multi_match["shots"] if shot["source_file"] == str(first)} == {"fixture-1", "fixture-2"}
        assert multi_match["player_outcome_statistics_by_fixture"]["fixture-1"]["91"]["blocks"] == 1
        assert multi_match["player_outcome_statistics_by_fixture"]["fixture-1"]["10"]["goals"] == 1
        assert multi_match["player_outcome_statistics_by_fixture"]["fixture-1"]["10"]["shots_on_target"] == 1
        assert multi_match["player_outcome_statistics_by_fixture"]["fixture-1"]["90"]["shots_faced"] == 1
        assert multi_match["goal_event_counts"]["OWN_GOAL"] == 1
        assert multi_match["own_goal_counts_by_fixture"]["fixture-own-goal"] == 1
        assert "goal_score_by_fixture" not in multi_match
        assert multi_match["player_outcome_statistics_by_fixture"]["fixture-own-goal"]["518273720"]["own_goals"] == 1
        assert multi_match["player_outcome_statistics_by_fixture"]["fixture-own-goal"]["518273720"].get("goals", 0) == 0
        # FATE-only groups are not shots and must not inflate the ledger.
        fate_only = Path(directory) / "fate_only.txt"
        fate_only.write_text(
            "[FC_Sim][MatchSetup] fixture_id=fixture-fate\n"
            "SHOT_OUTCOME_FATE shot_id=0:0 shooter=0 tick=500 outcome=out_of_play\n"
            "SHOT_OUTCOME_FATE shot_id=10:100 shooter=10 tick=600 outcome=goal\n",
            encoding="utf-8",
        )
        fate_filtered = build_ledger([fate_only])
        assert fate_filtered["shot_count"] == 0
        assert len(fate_filtered["unkeyed_fate_diagnostics"]) == 1
        assert fate_filtered["unkeyed_fate_diagnostics"][0]["shot_id"] == "0:0"

        # Regression: the idle-ball KEEPER_FACED marker with shooter=0 is
        # diagnostic-only; a CREDIT-only goal still supplies its explicit
        # scorer identity without fabricating missing strike context.
        identity_edges = Path(directory) / "identity_edges.txt"
        identity_edges.write_text(
            "[FC_Sim][MatchSetup] fixture_id=fixture-identity\n"
            "SHOT_OUTCOME_KEEPER_FACED shot_id=0:0 shooter=0 goalkeeper=3930944424 outcome=GOAL_CONCEDED\n"
            "SHOT_OUTCOME_CREDIT shot_id=1823937053:0 shooter=1823937053 goalkeeper=0 outcome=GOAL source=GOAL_STAT_CREDIT\n",
            encoding="utf-8",
        )
        identity_ledger = build_ledger([identity_edges])
        assert identity_ledger["shot_count"] == 1
        assert len(identity_ledger["non_shot_keeper_faced_diagnostics"]) == 1
        assert identity_ledger["player_outcome_statistics"]["3930944424"]["shots_faced"] == 1
        assert identity_ledger["player_outcome_statistics_by_fixture"]["fixture-identity"]["3930944424"]["shots_faced"] == 1
        credit_only = identity_ledger["shots"][0]
        assert credit_only["shot_id"] == "1823937053:0"
        assert credit_only["shooter_id"] == "1823937053"
        assert credit_only["shooter_identity_source"] == "CREDIT"
        assert credit_only["actual_result"] == "GOAL"
        assert "INPUT" not in credit_only["observed_events"]
        assert credit_only["minute"] is None
        assert credit_only["shot_type"] is None
        assert identity_ledger["player_outcome_statistics"]["1823937053"]["goals"] == 1
        assert identity_ledger["player_outcome_statistics"]["1823937053"]["shots_total"] == 0

        match_end = Path(directory) / "match_end_in_flight.txt"
        match_end.write_text(
            "[FC_Sim][MatchSetup] fixture_id=fixture-end\n"
            "SHOT_OUTCOME_INPUT shot_id=77:100 shooter=77 event_tick=100 minute=90 shot_type=FootOpenPlay\n"
            "[FC_Sim][NativeEngineStage] stage=ENGINE_PLAY_RETURN fixture_id=fixture-end elapsed_ms=10 match_time_ms=18000\n",
            encoding="utf-8",
        )
        match_end_ledger = build_ledger([match_end])
        assert match_end_ledger["shots"][0]["actual_result"] == "UNRESOLVED"
        assert match_end_ledger["shots"][0]["terminal_state"] == "MATCH_END_IN_FLIGHT"
        assert match_end_ledger["shots"][0]["unresolved_reason"] == "MATCH_ENDED_BEFORE_SHOT_TERMINAL_EVENT"
        fixture_2_shot = next(shot for shot in multi_match["shots"] if shot["fixture_id"] == "fixture-2")
        assert fixture_2_shot["goalkeeper_identity_consistent"] is False
    assert parse_event("INFO SHOT_OUTCOME_BODY_SAVE shot_id=10:100 shooter=10 goalkeeper=90 result=BODY_CONTACT_SAVE")["event"] == "BODY_SAVE"
    assert parse_event("INFO SHOT_OUTCOME_SAVE_SNAPSHOT_MISSING shot_id=10:100 shooter=10 goalkeeper=90 reason=NO_PENDING_PHYSICS_SNAPSHOT")["event"] == "SAVE_SNAPSHOT_MISSING"
    assert parse_event("INFO SHOT_OUTCOME_HANDLING_SNAPSHOT_MISSING shot_id=10:100 shooter=10 goalkeeper=90 reason=NO_PENDING_HANDLING_OBSERVATION")["event"] == "HANDLING_SNAPSHOT_MISSING"
    assert parse_event("INFO SHOT_OUTCOME_DEFLECTION_SNAPSHOT_MISSING shot_id=10:100 shooter=10 goalkeeper=90 reason=NO_PENDING_DEFLECTION_OBSERVATION")["event"] == "DEFLECTION_SNAPSHOT_MISSING"
    assert parse_event("INFO SHOT_OUTCOME_SAVE_PATH shot_id=10:100 shooter=10 goalkeeper=90 path=KEEPER_BODY")["path"] == "KEEPER_BODY"
    assert parse_event("INFO SHOT_OUTCOME_SAVE_PATH_UNKEYED shooter=10 goalkeeper=90 path=UNCLASSIFIED")["event"] == "SAVE_PATH_UNKEYED"
    assert parse_event("INFO SHOT_OUTCOME_CREDIT_KEY_MISSING shooter=10 goalkeeper=90 outcome=SAVE")["event"] == "CREDIT_KEY_MISSING"
    print("[PASS] keyed save paths are joined; unkeyed diagnostics are retained separately")
    print("[PASS] KeeperBody saves and missing-snapshot diagnostics are parsed by original shot key")
    print("[PASS] shot events and goal stat credits join on source_file+fixture_id+shot_id")
    print("[PASS] goalkeeper identity falls back to strike snapshot without overriding actual contact identity")
    print("[PASS] SAFE_PARRY and committed TIP are treated as compatible keeper actions")
    print("[PASS] FATE-only lifecycle records are excluded from the shot ledger")
    print("[PASS] goal/save/off-target/block classified only from explicit events")
    print("[PASS] unkeyed FATE events are retained as diagnostics, never attached to arbitrary shots")
    print("[PASS] final-whistle in-flight shots are identified without inventing a shot result")
    print("[PASS] missing outcomes remain UNRESOLVED; no imputation")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", nargs="*", help="match log files; defaults to Log/*.txt and Log/*.log")
    parser.add_argument("--output", default="Log/shot_outcome_live_shot_ledger_log_bridge.json")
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
