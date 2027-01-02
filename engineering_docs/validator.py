"""Validate schema, IDs, parent relationships, provenance and dependencies."""
import json
from pathlib import Path
from jsonschema import Draft202012Validator, FormatChecker
from .relationships import references, dependency_cycles

SCHEMAS = Path(__file__).with_name("schemas")


def _schema(name):
    return json.loads((SCHEMAS / name).read_text(encoding="utf-8"))


def validate(store):
    errors = []
    project_validator = Draft202012Validator(_schema("project.schema.json"), format_checker=FormatChecker())
    errors.extend(f"project.yaml: {e.message}" for e in project_validator.iter_errors(store.project))
    variants = _schema("record.schema.json")["oneOf"]
    by_type = {s["properties"]["type"]["const"]: s for s in variants}
    for key, record in sorted(store.records.items()):
        schema = by_type.get(record.get("type"))
        if schema is None:
            errors.append(f"{key}: unknown record type")
            continue
        validator = Draft202012Validator(schema, format_checker=FormatChecker())
        for error in validator.iter_errors(record):
            location = ".".join(str(p) for p in error.path)
            errors.append(f"{key}{'.' + location if location else ''}: {error.message}")
    if errors:
        return errors
    for key, record in sorted(store.records.items()):
        for relation, target, kind in references(record):
            other = store.records.get(target)
            if other is None:
                errors.append(f"{key}: {relation} references missing ID {target}")
            elif target == key:
                errors.append(f"{key}: self-reference via {relation}")
            elif kind and other["type"] != kind:
                errors.append(f"{key}: {relation} must target {kind}, not {other['type']} ({target})")
        if record.get("status") == "superseded" and not any(l["relation"] == "superseded_by" for l in record.get("links", [])):
            errors.append(f"{key}: superseded record needs superseded_by link")
        if record["type"] == "test_result" and record["outcome"] in {"pass", "fail"}:
            if not any(store.records.get(s, {}).get("source_kind") in {"artifact", "manual_observation"}
                       for s in record["sources"]):
                errors.append(f"{key}: formal pass/fail requires artifact or documented manual observation evidence")
        if record["type"] == "evidence" and record["source_kind"] == "artifact" and not record.get("path"):
            errors.append(f"{key}: artifact evidence needs an artifact path")
    errors.extend("dependency cycle: " + " -> ".join(cycle) for cycle in dependency_cycles(store))
    return errors
