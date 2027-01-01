#!/usr/bin/env python3
"""Synthetic tests: no sudo, no live PCI or GPU access."""
import argparse
import contextlib
import importlib.util
import io
from pathlib import Path
import tempfile
import sys
import unittest
from unittest.mock import patch, Mock

sys.dont_write_bytecode = True

TOOL = Path(__file__).resolve().parents[1] / "tools/hardware-diagnostics.py"
spec = importlib.util.spec_from_file_location("hardware_diagnostics", TOOL)
hd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hd)

JOURNAL = """Jan 01 kernel: ahci 0000:00:1f.2: AHCI 0001.0300 32 slots 1/2 ports implemented (port mask 0x1)
Jan 01 kernel: ata2: DUMMY
Jan 01 kernel: ahci 0000:00:17.0: 2/2 ports implemented (port mask 0x3)
Jan 01 kernel: nouveau 0000:09:00.0: therm: GPU-Chef N004: thermal fuse[0x1a8]=0x00000000 raw[0x20400]=0x0000002c fuse_ok=0
Jan 01 kernel: nouveau 0000:09:00.0: GPU-Chef N004: hwmon temp: therm=1 attr_get=1 ret=-19
Jan 01 kernel: nouveau 0000:09:00.0: bus: MMIO write of badf1001 FAULT at 50405c [ PRIVRING ]
Jan 01 kernel: nouveau 0000:09:00.0: bus: MMIO write of ffff8a1f FAULT at 6013d4 [ PRIVRING ]
Jan 01 kernel: nouveau 0000:09:00.0: Direct firmware load for nouveau/nvd7_fuc084 failed with error -2
Jan 01 kernel: nouveau 0000:09:00.0: Direct firmware load for nouveau/nvd7_fuc084d failed with error -2
Jan 01 kernel: nouveau 0000:09:00.0: therm: GPU-Chef N004: thermal fuse[0x1a8]=0x00000000 raw[0x20400]=0x00000027 fuse_ok=0
Jan 01 kernel: nouveau 0000:01:00.0: therm: GPU-Chef N004: thermal fuse[0x1a8]=0x00000001 raw[0x20400]=0x00000030 fuse_ok=1
"""


class TestDiagnostics(unittest.TestCase):
    def test_journal(self):
        p = hd.parse_journal(JOURNAL)
        self.assertEqual(p["sata.journal.reported_port_map"], "0x1")
        self.assertEqual(p["sata.journal.reported_port_slots"], "2")
        self.assertEqual(p["sata.journal.ata2_dummy"], "yes")
        self.assertEqual(p["gpu.journal.n004.samples"], "2")
        self.assertEqual(p["gpu.journal.n004.first.raw_0x20400"], "0x0000002c")
        self.assertEqual(p["gpu.journal.n004.last.raw_0x20400"], "0x00000027")
        self.assertEqual(p["gpu.journal.n004.hwmon.first_result"], "-19")
        self.assertEqual(p["gpu.journal.privring_6013d4_count"], "1")
        self.assertEqual(p["gpu.journal.privring_50405c_count"], "1")
        self.assertEqual(p["gpu.journal.video_firmware_missing_count"], "2")
        self.assertIsNone(hd.parse_journal("")["gpu.journal.n004.samples"])
        self.assertIsNone(hd.parse_journal("some journal")["sata.journal.reported_port_map"])

    def test_pci_read_only_and_identity_gate(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            c = hd.Capture(root, ["sudo", "-n"], "sudo", root / "sys")
            c.values = {"sata.vendor": ("OK", "0x8086"), "sata.class": ("OK", "0x010601")}
            with patch.object(hd.shutil, "which", return_value="/mock/setpci"), patch.object(
                    hd.subprocess, "run", return_value=Mock(returncode=0, stdout="8101\n", stderr="")) as run:
                c.sata_config()
                self.assertEqual(run.call_count, 4)
                self.assertEqual([call.args[0][-1] for call in run.call_args_list],
                                 ["90.w", "92.w", "94.l", "98.l"])
                for call in run.call_args_list:
                    self.assertEqual(call.args[0][0:5], ["sudo", "-n", "setpci", "-s", hd.SATA])
                    self.assertFalse(any("=" in arg for arg in call.args[0]))
            c = hd.Capture(root, [], "no-sudo", root / "sys")
            c.values = {"sata.vendor": ("OK", "0x1234"), "sata.class": ("OK", "0x010601")}
            with patch.object(hd.subprocess, "run") as run:
                c.sata_config()
                run.assert_not_called()
            self.assertEqual(c.values["sata.pci_config.pcs.92.w"][0], "SKIPPED")

    def test_gpu_never_lspci(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            sys = root / "sys"
            gpu = sys / "bus/pci/devices" / hd.GPU
            gpu.mkdir(parents=True)
            c = hd.Capture(root, [], "no-sudo", sys)
            with patch.object(hd.subprocess, "run") as run:
                c.pci("gpu", hd.GPU)
                run.assert_not_called()
            self.assertEqual(c.values["gpu.present"], ("OK", "yes"))

    def test_read_only_cpu_sensors_multiple_instances(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for i, name in enumerate(("coretemp", "coretemp", "nouveau", "acpitz")):
                p = root / "sys/class/hwmon" / f"hwmon{i}"
                p.mkdir(parents=True)
                (p / "name").write_text(name)
                (p / "temp1_input").write_text(str(40000+i))
            c = hd.Capture(root, [], "no-sudo", root/"sys")
            c.cpu_thermal()
            self.assertEqual(c.values["thermal.coretemp.temp1.millidegree_c"], ("OK", "40000"))
            self.assertEqual(c.values["thermal.coretemp.temp1.hwmon1.millidegree_c"], ("OK", "40001"))
            self.assertFalse(any("nouveau" in key for key in c.values))

    def test_failed_journal_never_reports_zero_as_success(self):
        with tempfile.TemporaryDirectory() as d:
            c = hd.Capture(Path(d), [], "no-sudo")
            with patch.object(c, "cmd_file", return_value=("ERROR", JOURNAL)):
                c.journal()
            self.assertEqual(c.values["sata.journal.reported_port_map"][0], "ERROR")
            self.assertEqual(c.values["gpu.journal.n004.samples"][0], "ERROR")

    def test_compare_and_missing(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for label, status, value, kernel in (
                ("before", "OK", "0x1", "7.0.0-999-generic"),
                ("after", "NOT_OBSERVED", "", "7.0.0-56-generic"),
            ):
                p = root / (label + "-timestamp")
                p.mkdir()
                c = hd.Capture(p, [], "test")
                c.add("sata.journal.reported_port_map", value, status)
                c.add("boot.kernel_release", kernel)
                c.finish()
                (p / "metadata.txt").write_text(f"label={label}\n")
            args = argparse.Namespace(before="before", after="after", output_root=root)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(hd.compare(args), 0)
            self.assertIn("WARNING: reference condition differs: boot.kernel_release", out.getvalue())
            self.assertIn("before: OK: 0x1", out.getvalue())
            self.assertIn("after:  NOT_OBSERVED:", out.getvalue())
            shutil_copy = root / "before-second"
            shutil_copy.mkdir()
            (shutil_copy / "metadata.txt").write_text("label=before\n")
            (shutil_copy / "parameters.tsv").write_text((root/"before-timestamp/parameters.tsv").read_text())
            with self.assertRaisesRegex(ValueError, "ambiguous"):
                hd.resolve_snapshot("before", root)

    def test_complete_capture_fixture(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            sys = root / "sys"
            proc = root / "proc"
            sata = sys / "bus/pci/devices" / hd.SATA
            gpu = sys / "bus/pci/devices" / hd.GPU
            for device, vendor, cls in ((sata, "0x8086", "0x010601"),
                                        (gpu, "0x10de", "0x030200")):
                device.mkdir(parents=True)
                (device / "vendor").write_text(vendor)
                (device / "class").write_text(cls)
                (device / "power").mkdir()
                (device / "power/runtime_status").write_text("suspended" if device == gpu else "active")
            proc.mkdir()
            (proc / "cmdline").write_text("quiet splash")
            real_capture = hd.Capture
            def fixture(out, prefix, privilege):
                return real_capture(out, prefix, privilege, sys, proc)
            def run(args, **kwargs):
                if args[0] == "journalctl":
                    return Mock(returncode=0, stdout=JOURNAL, stderr="")
                if args[0] == "setpci":
                    return Mock(returncode=0, stdout="8101", stderr="")
                if args[0] == "find":
                    return Mock(returncode=1, stdout="", stderr="no ACPI")
                return Mock(returncode=0, stdout="fixture", stderr="")
            args = argparse.Namespace(label="before", output_root=root/"logs", no_sudo=True)
            with patch.object(hd, "Capture", side_effect=fixture), patch.object(
                    hd, "privilege_prefix", return_value=([], "no-sudo")), patch.object(
                    hd.shutil, "which", return_value="/mock/command"), patch.object(
                    hd.subprocess, "run", side_effect=run), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(hd.collect(args), 0)
            out = hd.resolve_snapshot("before", root/"logs")
            p = hd.load_parameters(out)
            self.assertEqual(p["sata.journal.reported_port_map"], ("OK", "0x1"))
            self.assertEqual(p["gpu.runtime_status.before"], ("OK", "suspended"))
            self.assertEqual(p["gpu.runtime_status.after"], ("OK", "suspended"))
            self.assertTrue((out/"command-status.tsv").is_file())
            self.assertTrue((out/"hardware-journal.log").is_file())

    def test_capture_cli_no_sudo_without_privileged_calls(self):
        with patch.object(hd.os, "geteuid", return_value=1000), patch.object(hd.subprocess, "run") as run:
            self.assertEqual(hd.privilege_prefix(True), ([], "no-sudo"))
            run.assert_not_called()


if __name__ == "__main__":
    unittest.main(verbosity=2)
