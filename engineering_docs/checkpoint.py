"""Plan and apply explicit checkpoint operations against validated YAML records."""
import copy
from dataclasses import dataclass
from difflib import unified_diff
import os
from pathlib import Path
import re
import stat
import tempfile

import yaml

from .loader import DIRECTORIES, Store, _load_yaml, load
from .validator import validate

FORMAT = "engineering-checkpoint/v1"
LIST_FIELDS = {"sources", "links", "requirements", "implementation_attempts"}
OP_FIELDS = {
    "replace": {"op", "id", "field", "expected", "value"},
    "append_unique": {"op", "id", "field", "value"},
    "create": {"op", "record"},
}


@dataclass
class Change:
    path: Path
    before: bytes | None
    after: bytes
    mode: int


@dataclass
class Plan:
    root: Path
    baseline: Store
    changes: list[Change]
    operation_count: int
    review: list

    def diff(self):
        chunks = []
        for c in self.changes:
            rel = c.path.relative_to(self.root).as_posix()
            before = c.before.decode("utf-8").splitlines(keepends=True) if c.before else []
            after = c.after.decode("utf-8").splitlines(keepends=True)
            chunks.extend(unified_diff(before, after,
                                       fromfile=f"a/engineering/{rel}" if c.before is not None else "/dev/null",
                                       tofile=f"b/engineering/{rel}"))
        return "".join(chunks)


def _require_valid(store):
    errors = validate(store)
    if errors:
        raise ValueError("Invalid engineering data:\n" + "\n".join(errors))


def _project_key(value):
    # The seed project ID is GPUCHEF; checkpoints use gpu-chef.
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_-]+", value):
        raise ValueError("Invalid project identifier")
    return value.lower().replace("-", "").replace("_", "")


def _equal(left, right):
    """Use type-aware equality (e.g. True is not the integer 1)."""
    if type(left) is not type(right):
        return False
    if isinstance(left, list):
        return len(left) == len(right) and all(_equal(a, b) for a, b in zip(left, right))
    if isinstance(left, dict):
        return left.keys() == right.keys() and all(_equal(left[k], right[k]) for k in left)
    return left == right


def _safe_path(root, path):
    if not path.is_relative_to(root):
        raise ValueError(f"Destination is outside source directory: {path}")
    for p in (path, *path.parents):
        if p.is_symlink():
            raise ValueError(f"Refusing symlink: {p}")


def _snapshot(path):
    if not path.exists():
        return None
    if not path.is_file():
        raise ValueError(f"Not a regular record file: {path}")
    return path.read_bytes()


def plan_checkpoint(source, checkpoint):
    root = Path(source).absolute()
    _safe_path(root, root)
    checkpoint = Path(checkpoint)
    # Checkpoints are not records and must not live inside the SSOT.
    if checkpoint.resolve().is_relative_to(root.resolve()):
        raise ValueError("Keep checkpoint files outside the engineering source directory")
    data = _load_yaml(checkpoint)
    if set(data) != {"format", "project", "operations", "review"} or data["format"] != FORMAT:
        raise ValueError(f"Expected {FORMAT} with format, project, operations and review")
    if not isinstance(data["operations"], list) or not isinstance(data["review"], list):
        raise ValueError("operations and review must be lists")
    if any(not isinstance(item, dict) for item in data["review"]):
        raise ValueError("review items must be mappings")

    baseline = load(root)
    _require_valid(baseline)
    if _project_key(data["project"]) != _project_key(baseline.project["id"]):
        raise ValueError(f"Checkpoint project {data['project']!r} does not match {baseline.project['id']!r}")
    records = copy.deepcopy(baseline.records)
    touched = set()
    for index, operation in enumerate(data["operations"], 1):
        try:
            if not isinstance(operation, dict):
                raise ValueError("operation must be a mapping")
            name = operation.get("op")
            if not isinstance(name, str) or name not in OP_FIELDS or set(operation) != OP_FIELDS[name]:
                raise ValueError("unknown operation or incorrect operation fields")
            if name == "create":
                record = operation["record"]
                if (not isinstance(record, dict) or not isinstance(record.get("id"), str)
                        or not isinstance(record.get("type"), str)):
                    raise ValueError("create requires a complete record with string id and type")
                key = record["id"]
                if key in records:
                    raise ValueError(f"record already exists: {key}")
                records[key] = copy.deepcopy(record)
                touched.add(key)
                continue

            key, field = operation["id"], operation["field"]
            if not isinstance(key, str) or key not in records:
                raise ValueError(f"unknown record ID: {key!r}")
            if not isinstance(field, str) or field in {"id", "type"}:
                raise ValueError(f"immutable or invalid field: {field!r}")
            record = records[key]
            if name == "replace":
                if field not in record:
                    raise ValueError(f"cannot replace missing field {key}.{field}")
                if not _equal(record[field], operation["expected"]):
                    raise ValueError(f"conflict: {key}.{field} differs from expected\n"
                                     f"  expected: {operation['expected']!r}\n"
                                     f"  current:  {record[field]!r}")
                record[field] = copy.deepcopy(operation["value"])
            else:
                if field not in LIST_FIELDS:
                    raise ValueError(f"append_unique not supported for {field!r}")
                if field not in record:
                    record[field] = []
                if not isinstance(record[field], list):
                    raise ValueError(f"{key}.{field} is not a list")
                if not any(_equal(v, operation["value"]) for v in record[field]):
                    record[field].append(copy.deepcopy(operation["value"]))
            touched.add(key)
        except (ValueError, KeyError, TypeError) as exc:
            raise ValueError(f"Operation {index}: {exc}") from exc

    # Whole-project validation includes cross-record references and cycles.
    _require_valid(Store(baseline.project, records, baseline.paths))
    changes = []
    for key in sorted(touched):
        record = records[key]
        old = baseline.records.get(key)
        if old is not None and _equal(old, record):
            continue
        if key in baseline.paths:
            path = baseline.paths[key]
        else:
            directory = root / DIRECTORIES[record["type"]]
            if record["type"] == "story":
                directory /= record["epic"]
            path = directory / (key + ".yaml")
        _safe_path(root, path)
        before = _snapshot(path)
        if old is None:
            if before is not None:
                raise ValueError(f"create destination exists: {path}")
        elif before is None or not _equal(_load_yaml(path), old) or _snapshot(path) != before:
            raise ValueError(f"Record changed while planning: {path}")
        mode = stat.S_IMODE(path.stat().st_mode) if before is not None else 0o644
        after = yaml.safe_dump(record, sort_keys=False, allow_unicode=True, width=100).encode("utf-8")
        changes.append(Change(path, before, after, mode))
    return Plan(root, baseline, changes, len(data["operations"]), data["review"])


def _atomic_write(path, content, mode):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=".checkpoint-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(name, mode)
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def apply_plan(plan):
    """Recheck the baseline, write each file atomically, roll back on ordinary errors.

    Multiple files are not one filesystem transaction; keep a Git checkpoint
    and avoid concurrent edits while applying.
    """
    now = load(plan.root)
    _require_valid(now)
    if not (_equal(now.project, plan.baseline.project)
            and _equal(now.records, plan.baseline.records)
            and now.paths == plan.baseline.paths):
        raise ValueError("Engineering data changed after planning; rerun dry run")
    for change in plan.changes:
        _safe_path(plan.root, change.path)
        if _snapshot(change.path) != change.before:
            raise ValueError(f"File changed after planning: {change.path}")
    written = []
    try:
        for change in plan.changes:
            _safe_path(plan.root, change.path)
            if _snapshot(change.path) != change.before:
                raise ValueError(f"File changed during apply: {change.path}")
            _atomic_write(change.path, change.after, change.mode)
            written.append(change)
        _require_valid(load(plan.root))
    except (OSError, ValueError, KeyboardInterrupt) as exc:
        rollback_errors = []
        for change in reversed(written):
            try:
                _safe_path(plan.root, change.path)
                if _snapshot(change.path) != change.after:
                    raise ValueError("file changed outside this operation; not overwritten")
                if change.before is None:
                    change.path.unlink()
                else:
                    _atomic_write(change.path, change.before, change.mode)
            except (OSError, ValueError) as rollback_exc:
                rollback_errors.append(f"{change.path}: {rollback_exc}")
        if rollback_errors:
            raise ValueError(f"Apply failed: {exc}; rollback incomplete:\n" + "\n".join(rollback_errors)) from exc
        raise ValueError(f"Apply failed; changes rolled back: {exc}") from exc


def run_checkpoint(source, checkpoint, apply=False):
    plan = plan_checkpoint(source, checkpoint)
    print(f"Validated {plan.operation_count} operations; {len(plan.changes)} record files would change.")
    print(f"{len(plan.review)} review items (not applied):")
    for item in plan.review:
        print(f"  - {item.get('topic', 'Untitled review item')}")
    if plan.changes:
        print(plan.diff(), end="")
    if apply:
        apply_plan(plan)
        print(f"Applied {len(plan.changes)} record changes. Regenerate Markdown separately.")
    else:
        print("Dry run: no files written.")
