"""Derive coverage from linked requirements, tests and runs."""
from collections import defaultdict


def coverage(store):
    by_requirement, by_test = defaultdict(list), defaultdict(list)
    for test in store.of_type("test_case"):
        for req in test["requirements"]:
            by_requirement[req].append(test)
    for result in store.of_type("test_result"):
        by_test[result["test"]].append(result)
    rows = []
    for req in store.of_type("requirement"):
        tests = by_requirement[req["id"]]
        runs = [r for t in tests for r in by_test[t["id"]]]
        # Do not claim global verification across mixed builds/configurations.
        if not tests:
            state = "missing test"
        elif not runs:
            state = "not run"
        elif any(r["outcome"] == "fail" for r in runs):
            state = "failure recorded"
        elif all(any(r["outcome"] == "pass" for r in by_test[t["id"]]) for t in tests):
            state = "pass recorded for each test (scope review needed)"
        elif any(r["outcome"] == "observed" for r in runs):
            state = "historical observation"
        else:
            state = "incomplete"
        rows.append(dict(requirement=req, tests=tests, runs=runs, state=state))
    return rows
