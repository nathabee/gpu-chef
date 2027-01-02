"""Importer tests include the five operations from the first GPUChef checkpoint."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import yaml

from engineering_docs.checkpoint import plan_checkpoint, apply_plan, _atomic_write
from engineering_docs.loader import load
from engineering_docs.validator import validate

# Operations reconstructed from CHK-202701020820 as supplied in conversation.
# The review topics are retained for testing that they never change records.
FIRST_CHECKPOINT = """format: engineering-checkpoint/v1
project: gpu-chef
operations:
  - op: replace
    id: EV-0005
    field: description
    expected: >-
      Conversation excerpt from objdump of NVIDIA 390.157 nv-kernel.o_binary, including symbols
      _nv007556rm and _nv007561rm. No semantic classification established.
    value: >-
      User-provided readelf, nm and objdump output from NVIDIA 390.157
      nv-kernel.o_binary. The ELF symbol table retains original object-file
      names despite anonymized function names. Relevant objects include
      devinit_volt.o, voltdev_pwm.o, voltdev_pwm_sci.o and clkgf117.o.
      Disassembly was supplied for _nv001155rm, _nv007535rm, _nv007553rm,
      _nv007556rm and _nv007561rm. This constitutes static binary evidence,
      not runtime hardware verification.
  - op: replace
    id: SP-0201
    field: description
    expected: >-
      Analyze call sites and data flow for _nv007556rm and _nv007561rm; document confidence and
      evidence.
    value: >-
      Analyze NVIDIA RM voltage-management functions and their hardware
      dependencies.
      Observed:
      _nv007556rm implements ascending bubble sorting of an array of
      pointers, comparing the first unsigned 32-bit field of each entry.
      _nv007561rm performs configuration checks, table lookup and indirect
      function calls.
      _nv001155rm generates bounded table entries using signed interpolation.
      _nv007535rm obtains a value through an indirect callback, matches it
      against the second field of a table entry and returns the first field.
      _nv007553rm performs table lookup followed by hardware-dependent
      callbacks.
      Reconstructed SCI table structure offsets include 0x8f8 for the
      entry count and 0x900 for the pointer array.
      Hypothesis:
      These functions implement PWM voltage-table construction, lookup,
      sorting and initialization or synchronization. The returned voltage
      may represent a programmed target rather than a physical measurement.
      The actual GF117 hardware backend, register addresses and runtime
      execution path remain unverified.
  - op: append_unique
    id: SP-0201
    field: sources
    value: EV-0005
  - op: replace
    id: US-0205
    field: status
    expected: planned
    value: in_progress
  - op: replace
    id: US-0207
    field: status
    expected: planned
    value: in_progress
review:
  - topic: Checkpoint baseline
  - topic: GF117 voltage backend mismatch
  - topic: NVIDIA reference operating system
  - topic: Reference driver comparison
  - topic: Development constraints
"""


class CheckpointTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "engineering"
        # A self-contained minimal baseline: tests must still pass after the
        # real project records have been updated by this checkpoint.
        self.source.mkdir()
        (self.source / "project.yaml").write_text(yaml.safe_dump(dict(
            schema_version=1, id="GPUCHEF", title="GPUChef test fixture",
            description="Isolated test data", as_of="2027-01-02")))
        def seed(directory, **record):
            path = self.source / directory / (record["id"] + ".yaml")
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(yaml.safe_dump(record, sort_keys=False))
        seed("initiatives", id="INIT-02", type="initiative",
             title="Driver engineering", description="Fixture")
        seed("epics", id="EP-02", type="epic", initiative="INIT-02",
             title="Reverse engineering", description="Fixture")
        for key in ("US-0202", "US-0205", "US-0206", "US-0207"):
            seed("stories/EP-02", id=key, type="story", epic="EP-02",
                 title=key, status="planned")
        operations = yaml.safe_load(FIRST_CHECKPOINT)["operations"]
        seed("evidence", id="EV-0005", type="evidence",
             title="Reverse engineering history", source_kind="conversation",
             description=operations[0]["expected"])
        seed("investigations", id="SP-0201", type="investigation", epic="EP-02",
             title="Identify semantics of two NVIDIA RM functions", status="open",
             description=operations[1]["expected"], links=[
                 dict(relation="relates_to", target="US-0202"),
                 dict(relation="relates_to", target="US-0206")])
        self.checkpoint = self.root / "checkpoints" / "CHK-202701020820.yaml"
        self.checkpoint.parent.mkdir()
        self.checkpoint.write_text(FIRST_CHECKPOINT)

    def bytes_map(self):
        return {p.relative_to(self.source): p.read_bytes() for p in self.source.rglob("*.yaml")}

    def write_operations(self, ops, project="gpu-chef", review=None):
        self.checkpoint.write_text(yaml.safe_dump(dict(
            format="engineering-checkpoint/v1", project=project, operations=ops,
            review=review or []), sort_keys=False))

    def test_real_checkpoint_dry_run_and_apply(self):
        before = self.bytes_map()
        checkpoint_bytes = self.checkpoint.read_bytes()
        plan = plan_checkpoint(self.source, self.checkpoint)
        self.assertEqual(plan.operation_count, 5)
        self.assertEqual(len(plan.changes), 4)
        self.assertEqual(len(plan.review), 5)
        self.assertEqual(before, self.bytes_map())
        self.assertIn("US-0205.yaml", plan.diff())
        apply_plan(plan)
        store = load(self.source)
        self.assertEqual(validate(store), [])
        self.assertEqual(store.records["US-0205"]["status"], "in_progress")
        self.assertEqual(store.records["US-0207"]["status"], "in_progress")
        self.assertIn("EV-0005", store.records["SP-0201"]["sources"])
        self.assertIn("runtime hardware verification", store.records["EV-0005"]["description"])
        self.assertEqual(len(before), len(self.bytes_map()))
        self.assertEqual(4, sum(before[p] != current for p, current in self.bytes_map().items()))
        self.assertEqual(self.checkpoint.read_bytes(), checkpoint_bytes)
        with self.assertRaisesRegex(ValueError, "conflict"):
            plan_checkpoint(self.source, self.checkpoint)

    def test_conflict_after_valid_operation_does_not_write(self):
        ops = yaml.safe_load(FIRST_CHECKPOINT)["operations"]
        ops[-1]["expected"] = "done"
        self.write_operations(ops)
        before = self.bytes_map()
        with self.assertRaisesRegex(ValueError, "conflict"):
            plan_checkpoint(self.source, self.checkpoint)
        self.assertEqual(before, self.bytes_map())

    def test_bad_reference_no_write(self):
        self.write_operations([dict(op="append_unique", id="SP-0201", field="sources", value="EV-9999")])
        before = self.bytes_map()
        with self.assertRaisesRegex(ValueError, "missing ID"):
            plan_checkpoint(self.source, self.checkpoint)
        self.assertEqual(before, self.bytes_map())

    def test_malformed_yaml_no_write(self):
        self.checkpoint.write_text("format: engineering-checkpoint/v1\\\n\\- op: replace")
        before = self.bytes_map()
        with self.assertRaises(ValueError):
            plan_checkpoint(self.source, self.checkpoint)
        self.assertEqual(before, self.bytes_map())

    def test_duplicate_key_rejected(self):
        self.checkpoint.write_text(FIRST_CHECKPOINT + "\nproject: another\n")
        with self.assertRaisesRegex(ValueError, "duplicate YAML key"):
            plan_checkpoint(self.source, self.checkpoint)

    def test_create_and_link_in_same_checkpoint(self):
        self.write_operations([
            dict(op="append_unique", id="SP-0201", field="sources", value="EV-0099"),
            dict(op="create", record=dict(id="EV-0099", type="evidence",
                 title="Test evidence", source_kind="conversation", description="Fixture"))])
        plan = plan_checkpoint(self.source, self.checkpoint)
        self.assertEqual(len(plan.changes), 2)
        apply_plan(plan)
        store = load(self.source)
        self.assertIn("EV-0099", store.records)
        self.assertEqual(validate(store), [])
        self.assertTrue((self.source / "evidence/EV-0099.yaml").is_file())
        with self.assertRaisesRegex(ValueError, "already exists"):
            plan_checkpoint(self.source, self.checkpoint)

    def test_append_missing_list_and_duplicate(self):
        op = dict(op="append_unique", id="SP-0201", field="sources", value="EV-0005")
        self.write_operations([op, op])
        plan = plan_checkpoint(self.source, self.checkpoint)
        apply_plan(plan)
        self.assertEqual(load(self.source).records["SP-0201"]["sources"], ["EV-0005"])
        self.assertEqual(plan_checkpoint(self.source, self.checkpoint).changes, [])

    def test_wrong_project_rejected(self):
        self.write_operations([], project="other-project")
        with self.assertRaisesRegex(ValueError, "does not match"):
            plan_checkpoint(self.source, self.checkpoint)

    def test_immutable_identity_rejected(self):
        self.write_operations([dict(op="replace", id="US-0205", field="id",
                                    expected="US-0205", value="US-9999")])
        with self.assertRaisesRegex(ValueError, "immutable"):
            plan_checkpoint(self.source, self.checkpoint)

    def test_review_only_does_not_apply(self):
        self.write_operations([], review=[dict(topic="Hypothesis", status="done")])
        before = self.bytes_map()
        plan = plan_checkpoint(self.source, self.checkpoint)
        apply_plan(plan)
        self.assertEqual(before, self.bytes_map())

    def test_changed_after_planning(self):
        plan = plan_checkpoint(self.source, self.checkpoint)
        p = self.source / "stories/EP-02/US-0205.yaml"
        p.write_text(p.read_text().replace("status: planned", "status: done"))
        before = self.bytes_map()
        with self.assertRaisesRegex(ValueError, "changed after planning"):
            apply_plan(plan)
        self.assertEqual(before, self.bytes_map())

    def test_rollback_on_write_error(self):
        plan = plan_checkpoint(self.source, self.checkpoint)
        before = self.bytes_map()
        calls = 0

        def fail_second(path, data, mode):
            nonlocal calls
            calls += 1
            if calls == 2:
                raise OSError("simulated failure")
            return _atomic_write(path, data, mode)

        with patch("engineering_docs.checkpoint._atomic_write", side_effect=fail_second):
            with self.assertRaisesRegex(ValueError, "rolled back"):
                apply_plan(plan)
        self.assertEqual(before, self.bytes_map())

    def test_internal_checkpoint_rejected(self):
        internal = self.source / "checkpoint.yaml"
        internal.write_text(FIRST_CHECKPOINT)
        with self.assertRaisesRegex(ValueError, "outside"):
            plan_checkpoint(self.source, internal)

    def test_wrong_schema_no_write(self):
        self.write_operations([dict(op="replace", id="US-0205", field="status",
                                    expected="planned", value="nonsense")])
        before = self.bytes_map()
        with self.assertRaisesRegex(ValueError, "Invalid engineering data"):
            plan_checkpoint(self.source, self.checkpoint)
        self.assertEqual(before, self.bytes_map())


if __name__ == "__main__":
    unittest.main()
