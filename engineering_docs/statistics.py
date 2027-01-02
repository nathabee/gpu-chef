"""Derived work and coverage statistics."""
from collections import Counter


def work_counts(stories):
    return dict(sorted(Counter(s["status"] for s in stories).items()))


def epic_status(stories):
    active = [s for s in stories if s["status"] != "superseded"]
    if not active:
        return "not scoped"
    states = {s["status"] for s in active}
    if states == {"done"}:
        return "done"
    if states == {"planned"}:
        return "planned"
    if states <= {"blocked", "done"} and "blocked" in states:
        return "blocked"
    if states <= {"planned", "open"}:
        return "open"
    return "in progress"
