"""Regression tests for the generic engine and seed data."""
from pathlib import Path
import tempfile
import unittest

from engineering_docs.generator import MARKER, build_views, sync_views
from engineering_docs.loader import load
from engineering_docs.relationships import reverse_index
from engineering_docs.traceability import coverage
from engineering_docs.validator import validate

ROOT=Path(__file__).resolve().parents[2]


class EngineTests(unittest.TestCase):
    def setUp(self):
        self.store=load(ROOT/"engineering")

    def test_seed_valid(self):
        self.assertEqual(validate(self.store), [])

    def test_corrected_backup(self):
        record=self.store.records["US-1101"]
        self.assertEqual(record["status"],"done")
        attempts={a["method"]:a for a in record["implementation_attempts"]}
        self.assertEqual(attempts["SFTP"]["status"],"abandoned")
        self.assertEqual(attempts["External SD card"]["destination"],"ubuntu-sav")
        self.assertEqual(self.store.records["US-1104"]["status"],"superseded")
        self.assertTrue(any(x["relation"]=="superseded_by" and x["target"]=="US-1103" for x in self.store.records["US-1104"]["links"]))

    def test_schema_errors(self):
        self.store.records["US-1101"]["status"]="invented"
        self.assertTrue(any("US-1101.status" in e for e in validate(self.store)))

    def test_missing_reference(self):
        self.store.records["US-1101"]["epic"]="EP-999"
        self.assertTrue(any("missing ID EP-999" in e for e in validate(self.store)))

    def test_wrong_reference_type(self):
        self.store.records["US-1101"]["epic"]="INIT-01"
        self.assertTrue(any("must target epic" in e for e in validate(self.store)))

    def test_cycle(self):
        a,b=self.store.records["US-1001"],self.store.records["US-1002"]
        a["links"]=[{"relation":"depends_on","target":b["id"]}]
        b["links"]=[{"relation":"depends_on","target":a["id"]}]
        self.assertTrue(any("dependency cycle" in e for e in validate(self.store)))

    def test_superseded_keeps_replacement(self):
        del self.store.records["US-1104"]["links"]
        self.assertTrue(any("needs superseded_by" in e for e in validate(self.store)))

    def test_no_formal_pass_from_conversation_only(self):
        self.store.records["TR-0802-01"]["outcome"]="pass"
        self.assertTrue(any("formal pass/fail" in e for e in validate(self.store)))

    def test_load_duplicate_yaml_keys(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            (root/"project.yaml").write_text("id: duplicate\nid: duplicate\n",encoding="utf-8")
            with self.assertRaisesRegex(ValueError,"duplicate YAML key"):
                load(root)

    def test_load_duplicate_ids(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            (root/"project.yaml").write_text("id: example\n",encoding="utf-8")
            for dir in (root/"stories"/"A",root/"stories"/"B"):
                dir.mkdir(parents=True)
                (dir/"US-0001.yaml").write_text("id: US-0001\ntype: story\n",encoding="utf-8")
            with self.assertRaisesRegex(ValueError,"duplicate ID"):
                load(root)

    def test_links_and_traceability(self):
        self.assertIn(("blocked_by","US-1003"),reverse_index(self.store)["BUG-1201"])
        rows={r["requirement"]["id"]:r for r in coverage(self.store)}
        self.assertEqual(rows["REQ-0802-01"]["state"],"historical observation")
        self.assertEqual(rows["REQ-0301-04"]["state"],"not run")

    def test_reproducibility_and_overview(self):
        views=build_views(self.store)
        self.assertEqual(views,build_views(self.store))
        for kind in ("story","epic"):
            for record in self.store.of_type(kind):
                self.assertIn(record["id"],views["OVERVIEW.md"])
                self.assertIn("records/"+record["id"]+".md",views)
        self.assertIn("ubuntu-sav",views["records/US-1101.md"])
        self.assertIn("401.33",views["TEST_REPORT.md"])
        with tempfile.TemporaryDirectory() as tmp:
            output=Path(tmp)
            self.assertTrue(sync_views(output,views,check=True))
            self.assertTrue(sync_views(output,views))
            self.assertFalse(sync_views(output,views,check=True))
            (output/"old.md").write_text(MARKER+"\nold generated")
            (output/"manual.md").write_text("manual")
            sync_views(output,views)
            self.assertFalse((output/"old.md").exists())
            self.assertTrue((output/"manual.md").exists())

    def test_protect_non_generated_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            output=Path(tmp)
            (output/"OVERVIEW.md").write_text("hand-written")
            with self.assertRaisesRegex(ValueError,"hand-written"):
                sync_views(output,build_views(self.store))
            self.assertEqual((output/"OVERVIEW.md").read_text(),"hand-written")

    def test_view_links_are_local_and_resolve(self):
        import re
        views=build_views(self.store)
        for filename,content in views.items():
            for href in re.findall(r"\]\(([^)]+\.md)\)",content):
                import posixpath
                target=posixpath.normpath(posixpath.join(posixpath.dirname(filename),href))
                self.assertIn(target,views,f"{filename}: {href}")


if __name__=="__main__":
    unittest.main()
