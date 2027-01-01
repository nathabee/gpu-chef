#!/usr/bin/env python3
"""GPU-Chef: read-only platform parameter capture and offline comparison."""

import argparse
import csv
import datetime as dt
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

VERSION = "1.0"
DEFAULT_ROOT = Path(__file__).resolve().parents[2]
SATA = "0000:00:1f.2"
GPU = "0000:09:00.0"
LABEL_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}\Z")
VALID_STATES = {"OK", "MISSING", "UNAVAILABLE", "ERROR", "SKIPPED", "NOT_OBSERVED"}


def one_line(value):
    return " ".join(str(value).split())


def utc_now():
    return dt.datetime.now(dt.timezone.utc)


def privilege_prefix(no_sudo):
    if os.geteuid() == 0:
        return [], "root"
    if no_sudo:
        return [], "no-sudo"
    if not shutil.which("sudo"):
        return [], "sudo-unavailable"
    print("Requesting read access for PCI configuration and kernel logs.", flush=True)
    try:
        result = subprocess.run(["sudo", "-v"], timeout=120, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return [], "sudo-unavailable"
    return (["sudo", "-n"], "sudo") if result.returncode == 0 else ([], "sudo-failed")


class Capture:
    def __init__(self, out, prefix, privilege, sys_root=Path("/sys"), proc_root=Path("/proc")):
        self.out = out
        self.prefix = prefix
        self.privilege = privilege
        self.sys = sys_root
        self.proc = proc_root
        self.values = {}
        self.commands = []

    def add(self, key, value="", status="OK"):
        if key in self.values:
            raise ValueError(f"duplicate parameter: {key}")
        self.values[key] = (status, one_line(value))

    def command(self, name, args, privileged=False, timeout=25):
        if not shutil.which(args[0]):
            self.commands.append((name, "UNAVAILABLE", "", f"{args[0]} not installed"))
            return "UNAVAILABLE", ""
        argv = (self.prefix if privileged else []) + list(args)
        try:
            proc = subprocess.run(argv, capture_output=True, text=True,
                                  errors="replace", timeout=timeout, check=False,
                                  env={**os.environ, "LC_ALL": "C"})
        except (OSError, subprocess.TimeoutExpired) as exc:
            self.commands.append((name, "ERROR", "", one_line(exc)))
            return "ERROR", ""
        status = "OK" if proc.returncode == 0 else "ERROR"
        self.commands.append((name, status, str(proc.returncode), one_line(proc.stderr)))
        return status, proc.stdout.strip()

    def cmd_value(self, key, args, privileged=False):
        status, value = self.command(key, args, privileged)
        self.add(key, value, status)
        return value if status == "OK" else None

    def cmd_file(self, name, args, privileged=False, timeout=25):
        status, output = self.command(name, args, privileged, timeout)
        (self.out / name).write_text(output + "\n" if output else "", encoding="utf-8")
        return status, output

    def read(self, key, path):
        try:
            content = Path(path).read_text(encoding="utf-8", errors="replace")
        except FileNotFoundError:
            self.add(key, "", "MISSING")
            return None
        except OSError as exc:
            self.add(key, one_line(exc), "ERROR")
            return None
        self.add(key, content)
        return content.strip()

    def link(self, key, path):
        try:
            target = Path(path).resolve(strict=True)
        except FileNotFoundError:
            self.add(key, "", "MISSING")
        except OSError as exc:
            self.add(key, str(exc), "ERROR")
        else:
            self.add(key, target.name)

    def pci(self, name, bdf):
        pci = self.sys / "bus/pci/devices" / bdf
        self.add(f"{name}.bdf", bdf)
        self.add(f"{name}.present", "yes" if pci.exists() else "no")
        for field in ("vendor", "device", "subsystem_vendor", "subsystem_device",
                      "class", "revision"):
            self.read(f"{name}.{field}", pci / field)
        self.link(f"{name}.driver", pci / "driver")
        self.read(f"{name}.runtime_status.before", pci / "power/runtime_status")
        self.read(f"{name}.power_control", pci / "power/control")
        # PCI config reads / lspci may resume a sleeping GPU. Do not query
        # GPU live PCI config here, even if it is active at this instant.
        if name == "sata" and pci.exists():
            self.cmd_file("pci-ahci.txt", ["lspci", "-nnvv", "-s", bdf], True)
        return pci

    def sata_config(self):
        vendor = self.values.get("sata.vendor")
        cls = self.values.get("sata.class")
        supported = (vendor == ("OK", "0x8086") and cls is not None
                     and cls[0] == "OK" and cls[1].startswith("0x0106"))
        for key, offset in (("map", "90.w"), ("pcs", "92.w"),
                            ("sclkgc", "94.l"), ("sclkgc2", "98.l")):
            name = f"sata.pci_config.{key}.{offset}"
            if supported:
                # Read only: no '=' argument and no setpci writes.
                self.cmd_value(name, ["setpci", "-s", SATA, offset], True)
            else:
                self.add(name, "Intel AHCI identity not confirmed", "SKIPPED")
        for path in sorted((self.sys / "class/ata_link").glob("link*")):
            try:
                resolved = path.resolve(strict=True)
            except OSError:
                continue
            if SATA not in resolved.parts:
                continue
            for field in ("sata_spd", "sata_spd_limit", "hw_sata_spd_limit"):
                self.read(f"sata.{path.name}.{field}", path / field)
        for mod in ("ahci", "libahci"):
            for path in sorted((self.sys / "module" / mod / "parameters").glob("*")):
                self.read(f"sata.module.{mod}.{path.name}", path)

    def modules(self, release):
        for mod in ("nouveau", "i915", "ahci", "libahci"):
            base = self.sys / "module" / mod
            self.add(f"module.{mod}.loaded", "yes" if base.exists() else "no")
            self.read(f"module.{mod}.running_srcversion", base / "srcversion")
        for field in ("filename", "srcversion", "vermagic", "signer"):
            self.cmd_value(f"module.nouveau.on_disk.{field}",
                           ["modinfo", "-k", release, "-F", field, "nouveau"])
        for mod, params in (("nouveau", ("config", "debug", "runpm", "modeset")),):
            for param in params:
                self.read(f"module.{mod}.parameter.{param}", self.sys / "module" / mod / "parameters" / param)

    def acpi_hashes(self):
        # Hash tables for comparison, never export their binary contents.
        base = self.sys / "firmware/acpi/tables"
        status, output = self.command("acpi-table-list",
            ["find", str(base), "-maxdepth", "2", "-type", "f", "-print"], True)
        self.add("acpi.table_listing", status, "OK" if status == "OK" else status)
        if status != "OK":
            return
        for line in sorted(set(output.splitlines())):
            path = Path(line)
            try:
                relative = path.relative_to(base)
            except ValueError:
                continue
            if not relative.parts or ".." in relative.parts:
                continue
            key = "acpi.sha256." + relative.as_posix()
            stat, value = self.command(key, ["sha256sum", "--", str(path)], True)
            digest = value.split(maxsplit=1)[0] if value else ""
            if stat == "OK" and not re.fullmatch(r"[a-fA-F0-9]{64}", digest):
                stat, digest = "ERROR", ""
            self.add(key, digest, stat)

    def cpu_thermal(self):
        # Only known CPU/ACPI devices. Never sample Nouveau hwmon here:
        # its raw diagnostic values are taken from the kernel journal.
        for path in sorted((self.sys / "class/hwmon").glob("hwmon*")):
            try:
                name = (path / "name").read_text().strip()
            except OSError:
                continue
            if name not in ("coretemp", "acpitz"):
                continue
            for sensor in sorted(path.glob("temp*_input")):
                match = re.fullmatch(r"temp([0-9]+)_input", sensor.name)
                if not match:
                    continue
                # hwmon numbering can move; prefer the chip/channel name,
                # but keep multiple instances distinct if present.
                key = f"thermal.{name}.temp{match.group(1)}"
                if key + ".millidegree_c" in self.values:
                    key = f"{key}.{path.name}"
                self.read(key + ".millidegree_c", sensor)
                label = path / (sensor.name.removesuffix("_input") + "_label")
                if label.exists():
                    self.read(key + ".label", label)

    def journal(self):
        status, output = self.cmd_file("kernel-journal.log",
            ["journalctl", "-b", "-k", "--no-pager", "-o", "short-iso"], True, 45)
        relevant = [line for line in output.splitlines()
                    if re.search(r"ahci|\bata\d+[: ]|nouveau|i915|ACPI|lockdown|secure boot",
                                 line, re.I)]
        (self.out / "hardware-journal.log").write_text(
            "\n".join(relevant) + ("\n" if relevant else ""), encoding="utf-8")
        fields = parse_journal(output)
        for key, value in fields.items():
            self.add(key, value or "", status if status != "OK" else
                     ("OK" if value is not None else "NOT_OBSERVED"))

    def finish(self):
        with (self.out / "parameters.tsv").open("w", encoding="utf-8", newline="") as dest:
            w = csv.writer(dest, delimiter="\t", lineterminator="\n")
            w.writerow(("parameter", "status", "value"))
            for key, (status, value) in sorted(self.values.items()):
                w.writerow((key, status, value))
        with (self.out / "command-status.tsv").open("w", encoding="utf-8", newline="") as dest:
            w = csv.writer(dest, delimiter="\t", lineterminator="\n")
            w.writerow(("command", "status", "exit_code", "stderr"))
            w.writerows(self.commands)


def parse_journal(journal):
    """Distinguish reported effective AHCI state and N004 diagnostic samples."""
    result = {
        "sata.journal.ports_report": None,
        "sata.journal.reported_port_map": None,
        "sata.journal.reported_ports_implemented": None,
        "sata.journal.reported_port_slots": None,
        "sata.journal.ata2_dummy": None,
        "gpu.journal.n004.samples": None,
        "gpu.journal.n004.first.fuse_0x1a8": None,
        "gpu.journal.n004.first.raw_0x20400": None,
        "gpu.journal.n004.last.fuse_0x1a8": None,
        "gpu.journal.n004.last.raw_0x20400": None,
        "gpu.journal.n004.first.fuse_ok": None,
        "gpu.journal.n004.last.fuse_ok": None,
        "gpu.journal.n004.hwmon.first_result": None,
        "gpu.journal.privring_6013d4_count": None,
        "gpu.journal.privring_50405c_count": None,
        "gpu.journal.video_firmware_missing_count": None,
    }
    if not journal.strip():
        return result
    samples = []
    hwmon = []
    faults = {"6013d4": 0, "50405c": 0}
    missing = 0
    for line in journal.splitlines():
        # Restrict the AHCI map and GPU logs to the expected BDFs.
        if f"ahci {SATA}:" in line:
            m = re.search(r"(\d+)/(\d+) ports implemented\s*\(port mask (0x[0-9a-fA-F]+)\)", line)
            if m and result["sata.journal.reported_port_map"] is None:
                result["sata.journal.ports_report"] = m.group(0)
                result["sata.journal.reported_ports_implemented"] = m.group(1)
                result["sata.journal.reported_port_slots"] = m.group(2)
                result["sata.journal.reported_port_map"] = m.group(3).lower()
        # ata2 is a Linux-assigned label; not inherently a physical port id.
        if re.search(r"\bata2:\s+DUMMY\b", line):
            result["sata.journal.ata2_dummy"] = "yes"
        if f"nouveau {GPU}:" not in line:
            continue
        m = re.search(r"GPU-Chef N004: thermal fuse\[0x1a8\]=(0x[0-9a-fA-F]+) "
                      r"raw\[0x20400\]=(0x[0-9a-fA-F]+) fuse_ok=([01])", line)
        if m:
            samples.append(m.groups())
        m = re.search(r"GPU-Chef N004: hwmon temp: therm=\d+ attr_get=\d+ ret=(-?\d+)", line)
        if m:
            hwmon.append(m.group(1))
        m = re.search(r"FAULT at (?:0x)?(6013d4|50405c)\s+\[\s*PRIVRING\s*\]", line, re.I)
        if m:
            faults[m.group(1).lower()] += 1
        if re.search(r"Direct firmware load for nouveau/nvd7_fuc084d? failed", line):
            missing += 1
    # Zero counts mean no matching messages in the captured journal,
    # never proof that the hardware is fault-free.
    result["gpu.journal.n004.samples"] = str(len(samples))
    if samples:
        for which, sample in (("first", samples[0]), ("last", samples[-1])):
            for field, value in zip(("fuse_0x1a8", "raw_0x20400", "fuse_ok"), sample):
                result[f"gpu.journal.n004.{which}.{field}"] = value.lower()
    if hwmon:
        result["gpu.journal.n004.hwmon.first_result"] = hwmon[0]
    for addr, count in faults.items():
        result[f"gpu.journal.privring_{addr}_count"] = str(count)
    result["gpu.journal.video_firmware_missing_count"] = str(missing)
    return result


def collect(args):
    if not LABEL_RE.fullmatch(args.label):
        raise SystemExit("Invalid label; use 1–64 letters, digits, hyphens or underscores.")
    root = args.output_root.expanduser()
    root.mkdir(parents=True, exist_ok=True)
    prefix, privilege = privilege_prefix(args.no_sudo)
    out = Path(tempfile.mkdtemp(prefix=f"{args.label}-{utc_now():%Y%m%dT%H%M%SZ}-", dir=root))
    print(f"Capture: {out}", flush=True)
    c = Capture(out, prefix, privilege)
    release = os.uname().release
    (out / "metadata.txt").write_text(
        f"tool_version={VERSION}\nlabel={args.label}\n"
        f"utc={utc_now().isoformat()}\nprivilege={privilege}\n"
        f"kernel={release}\n"
        f"boot_id={Path('/proc/sys/kernel/random/boot_id').read_text().strip()}\n",
        encoding="utf-8")
    print("Firmware, boot and device identity...", flush=True)
    c.add("boot.kernel_release", release)
    c.add("boot.uefi", "yes" if (c.sys / "firmware/efi").exists() else "no")
    c.read("boot.lockdown", c.sys / "kernel/security/lockdown")
    c.read("boot.kernel_cmdline", c.proc / "cmdline")
    c.read("boot.kernel_taint", c.proc / "sys/kernel/tainted")
    c.cmd_value("boot.secure_boot", ["mokutil", "--sb-state"])
    c.cmd_file("efi-boot.txt", ["efibootmgr", "-v"], True)
    for field in ("sys_vendor", "product_name", "product_version", "board_vendor",
                  "board_name", "board_version", "bios_vendor", "bios_version", "bios_date"):
        c.read(f"dmi.{field}", c.sys / "class/dmi/id" / field)
    # Check only the public project certificate if available. mokutil may
    # return nonzero for the positive "already enrolled" message.
    candidates = (DEFAULT_ROOT / "packages/gpuchef-boot.cert.der",
                  DEFAULT_ROOT / "packages/build004-signed/gpuchef-boot.cert.der")
    cert = next((p for p in candidates if p.is_file()), None)
    if cert:
        status, value = c.command("mok-test", ["mokutil", "--test-key", str(cert)], True)
        # Some mokutil versions print the result on stderr. Preserve status log
        # and do not infer acceptance by matching a vague substring.
        messages = value.splitlines() + c.commands[-1][3].splitlines()
        expected = f"{cert} is already enrolled"
        if expected in [m.strip() for m in messages]:
            c.add("boot.project_mok", "enrolled")
        else:
            c.add("boot.project_mok", value or c.commands[-1][3],
                  status if status != "OK" else "NOT_OBSERVED")
    else:
        c.add("boot.project_mok", "public certificate unavailable", "MISSING")
    sata = c.pci("sata", SATA)
    gpu = c.pci("gpu", GPU)
    print("SATA configuration and module identity...", flush=True)
    c.sata_config()
    c.modules(release)
    c.cmd_file("storage.txt", ["lsblk", "-o", "NAME,TYPE,SIZE,ROTA,TRAN,MODEL"])
    print("ACPI hashes, CPU/ACPI temperatures and existing kernel messages...", flush=True)
    c.acpi_hashes()
    c.cpu_thermal()
    c.journal()
    c.read("sata.runtime_status.after", sata / "power/runtime_status")
    c.read("gpu.runtime_status.after", gpu / "power/runtime_status")
    c.finish()
    print("\nKey observations")
    for key in ("boot.kernel_release", "boot.secure_boot", "dmi.bios_version",
                "sata.pci_config.pcs.92.w", "sata.journal.reported_port_map",
                "module.nouveau.running_srcversion",
                "gpu.journal.n004.first.fuse_0x1a8", "gpu.journal.n004.first.raw_0x20400",
                "gpu.journal.n004.hwmon.first_result", "gpu.runtime_status.before",
                "gpu.runtime_status.after"):
        status, value = c.values[key]
        print(f"  {key}: {value if status == 'OK' else status}")
    issues = sum(status != "OK" for status, value in c.values.values())
    print(f"\nSnapshot: {out}\nNon-OK/missing observations: {issues}; inspect parameters.tsv and command-status.tsv.")
    print("No register writes, GPU stress test, firmware change, or reboot performed.")
    return 0


def load_parameters(directory):
    path = directory / "parameters.tsv"
    values = {}
    with path.open(encoding="utf-8", newline="") as f:
        reader = csv.reader(f, delimiter="\t")
        if next(reader, None) != ["parameter", "status", "value"]:
            raise ValueError(f"invalid header: {path}")
        for row in reader:
            if len(row) != 3 or row[0] in values or row[1] not in VALID_STATES:
                raise ValueError(f"invalid parameter row: {path}")
            values[row[0]] = tuple(row[1:])
    if not values:
        raise ValueError(f"empty snapshot: {path}")
    return values


def resolve_snapshot(ref, root):
    path = Path(ref).expanduser()
    if path.is_dir() and (path / "parameters.tsv").is_file():
        return path
    if LABEL_RE.fullmatch(ref):
        matches = sorted(p for p in root.glob(ref + "-*") if p.is_dir()
                         and (p / "parameters.tsv").is_file()
                         and (p / "metadata.txt").is_file()
                         and f"label={ref}" in (p / "metadata.txt").read_text().splitlines())
        if len(matches) == 1:
            return matches[0]
        if len(matches) > 1:
            raise ValueError("ambiguous label; specify exact snapshot path:\n" +
                             "\n".join(map(str, matches)))
    raise ValueError(f"snapshot not found: {ref}")


def compare(args):
    old = resolve_snapshot(args.before, args.output_root)
    new = resolve_snapshot(args.after, args.output_root)
    a, b = load_parameters(old), load_parameters(new)
    changed = []
    for key in sorted(a.keys() | b.keys()):
        x, y = a.get(key), b.get(key)
        if x != y:
            changed.append((key, x, y))
    print(f"Before: {old}\nAfter:  {new}")
    for key in ("boot.kernel_release", "module.nouveau.running_srcversion",
                "boot.secure_boot", "boot.kernel_cmdline"):
        if a.get(key) != b.get(key):
            print(f"WARNING: reference condition differs: {key}")
    def fmt(item):
        return "<not captured>" if item is None else f"{item[0]}: {item[1]}"
    for key, x, y in changed:
        print(f"\n{key}\n  before: {fmt(x)}\n  after:  {fmt(y)}")
    print(f"\nChanged/added/missing observations: {len(changed)}")
    print("Runtime readings and journal counts can vary normally; a change is not proof of a fault.")
    print("Unavailable or unobserved values are not hardware zeros.")
    if not changed:
        print("No differences in captured fields; this does not prove complete firmware equality.")
    return 0


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", action="version", version=VERSION)
    parser.add_argument("--output-root", type=Path,
                        default=DEFAULT_ROOT / "logs/hardware-diagnostics",
                        help="snapshot directory (default: project logs/hardware-diagnostics)")
    sub = parser.add_subparsers(dest="action", required=True)
    p = sub.add_parser("capture", help="capture existing values")
    p.add_argument("label")
    p.add_argument("--no-sudo", action="store_true", help="do not request sudo")
    p = sub.add_parser("compare", help="compare two snapshot paths or unique labels")
    p.add_argument("before")
    p.add_argument("after")
    p = sub.add_parser("list", help="list complete snapshots")
    args = parser.parse_args()
    args.output_root = args.output_root.expanduser()
    try:
        if args.action == "capture":
            return collect(args)
        if args.action == "compare":
            return compare(args)
        for directory in sorted(args.output_root.glob("*")):
            if directory.is_dir() and (directory / "parameters.tsv").is_file():
                print(directory)
        return 0
    except (OSError, ValueError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
