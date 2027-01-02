"""Compute references and reverse relationships without duplicate source data."""
from collections import defaultdict

# field -> (relation, required target kind, list-valued)
FIELDS = {
    "initiative": ("belongs_to", "initiative", False),
    "epic": ("belongs_to", "epic", False),
    "story": ("belongs_to", "story", False),
    "requirements": ("verifies", "requirement", True),
    "test": ("executes", "test_case", False),
    "build": ("runs_on", "build", False),
    "hardware": ("targets", "hardware", False),
    "sources": ("evidenced_by", "evidence", True),
}


def references(record):
    for field, (relation, target_kind, many) in FIELDS.items():
        if field in record:
            values = record[field] if many else [record[field]]
            for v in values:
                yield relation, v, target_kind
    for link in record.get("links", []):
        yield link["relation"], link["target"], None


def reverse_index(store):
    result = defaultdict(list)
    for record in store.records.values():
        for relation, target, _ in references(record):
            result[target].append((relation, record["id"]))
    return {k: sorted(v) for k, v in result.items()}


def dependency_cycles(store):
    """Report directed dependency cycles, deduplicated."""
    edges = {
        key: [target for relation, target, _ in references(record)
              if relation in {"depends_on", "blocked_by", "superseded_by"} and target in store.records]
        for key, record in store.records.items()
    }
    complete, active, stack, cycles = set(), set(), [], []
    def visit(key):
        if key in active:
            cycles.append(stack[stack.index(key):] + [key])
            return
        if key in complete:
            return
        active.add(key)
        stack.append(key)
        for target in edges[key]:
            visit(target)
        stack.pop()
        active.remove(key)
        complete.add(key)
    for key in sorted(edges):
        visit(key)
    return cycles
