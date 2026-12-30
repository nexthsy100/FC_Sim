"""Explicit club exclusions for offline test corpora only."""

EXCLUDED_TEST_CLUB_IDS = frozenset({"PAJU_FRONTIER"})


def is_test_club_in_scope(club_id: object) -> bool:
    return str(club_id or "") not in EXCLUDED_TEST_CLUB_IDS


def is_test_player_in_scope(player: dict) -> bool:
    return is_test_club_in_scope(player.get("club_id", ""))
