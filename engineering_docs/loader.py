"""Load authoritative YAML records; reject duplicate YAML keys."""
from dataclasses import dataclass
from pathlib import Path
import yaml

DIRECTORIES = {
    "initiative": "initiatives", "epic": "epics", "story": "stories",
    "requirement": "requirements", "defect": "defects",
    "investigation": "investigations", "test_case": "test-cases",
    "test_result": "test-results", "hardware": "hardware", "build": "builds",
    "decision": "decisions", "event": "events", "evidence": "evidence",
}


class UniqueKeyLoader(yaml.SafeLoader):
    pass


def _unique_mapping(loader, node, deep=False):
    loader.flatten_mapping(node)
    pairs = loader.construct_pairs(node, deep=deep)
    result = {}
    for key, value in pairs:
        if key in result:
            raise yaml.constructor.ConstructorError(
                None, None, f"duplicate YAML key: {key!r}", node.start_mark
            )
        result[key] = value
    return result


UniqueKeyLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _unique_mapping
)


@dataclass
class Store:
    project: dict
    records: dict
    paths: dict

    def of_type(self, kind):
        return [r for _, r in sorted(self.records.items()) if r.get("type") == kind]


def _load_yaml(path):
    try:
        data = yaml.load(path.read_text(encoding="utf-8"), Loader=UniqueKeyLoader)
    except (OSError, yaml.YAMLError, TypeError) as exc:
        raise ValueError(f"{path}: {exc}") from exc
    if not isinstance(data, dict):
        raise ValueError(f"{path}: expected a YAML mapping")
    return data


def load(root):
    root = Path(root)
    project = _load_yaml(root / "project.yaml")
    records, paths = {}, {}
    for path in sorted(root.rglob("*")):
        if not path.is_file() or path.suffix not in (".yaml", ".yml") or path == root / "project.yaml":
            continue
        r = _load_yaml(path)
        key = r.get("id")
        if not isinstance(key, str):
            raise ValueError(f"{path}: missing string id")
        if key in records:
            raise ValueError(f"duplicate ID {key}: {paths[key]} and {path}")
        directory = DIRECTORIES.get(r.get("type"))
        if not directory or path.relative_to(root).parts[0] != directory:
            raise ValueError(f"{path}: unexpected directory or record type")
        if path.stem != key:
            raise ValueError(f"{path}: filename must match ID {key}")
        records[key], paths[key] = r, path
    return Store(project, records, paths)
