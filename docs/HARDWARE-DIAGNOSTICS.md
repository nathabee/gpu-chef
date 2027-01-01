# GPU-Chef — Shared hardware diagnostics

[Development](DEVELOPMENT.md) | [Hardware initialization research](HARDWARE-INITIALIZATION.md) | [Laptop](LAPTOP.md)

## Purpose

The common hardware diagnostic tool records platform parameters for repeatable
comparisons between normal boots, firmware configuration changes, and Nouveau
module variants. It complements the existing general snapshot and benchmark
scripts; it does not replace them.

Use Python 3 (standard library only). Ubuntu's existing tools such as pciutils,
mokutil, kmod and systemd journal are used when present. Optional unavailable
commands are reported rather than installed automatically.

## Files and deployment

Source: `scripts/tools/hardware-diagnostics.py`

Tests: `scripts/tests/test-hardware-diagnostics.py`

The common deployment builder includes this specific tool under
`deploy/gpu-chef/scripts/tools/`. It does not recursively copy the development
tools directory or private data. The diagnostic tool itself is independent
of kernel compilation and module signing.

If an existing USB deployment already includes the Nouveau selector, update
it in place with the tool and documentation rather than regenerating the
common deployment just to add this tool. The current shared deploy builder
archives and recreates the deployment directory; regenerating it may require
re-adding the independently generated Nouveau selector.

From the development PC, after applying the diagnostic-tool patch:

```bash
cd ~/coding/github/gpu-chef

python3 scripts/tests/test-hardware-diagnostics.py

test -d deploy/gpu-chef/scripts
mkdir -p deploy/gpu-chef/scripts/tools
install -m 755 scripts/tools/hardware-diagnostics.py \
    deploy/gpu-chef/scripts/tools/
cp -p docs/HARDWARE-DIAGNOSTICS.md deploy/gpu-chef/docs/
```

Copy the tool and doc into the equivalent folders of the existing USB/laptop
deployment. Do not copy private keys, kernel worktrees or old logs.

## Capture on the laptop

```bash
cd ~/gpu-chef
python3 scripts/tools/hardware-diagnostics.py capture before-reset
```

Use a normal user account. The tool requests sudo once for optional privileged
read operations. For an explicitly unprivileged run, append `--no-sudo`; some
PCI configuration, ACPI or kernel journal information may then be unavailable.
The tool does not disable Secure Boot or lockdown.

On a later boot, only after an independently approved and documented change:

```bash
python3 scripts/tools/hardware-diagnostics.py capture after-reset
python3 scripts/tools/hardware-diagnostics.py compare before-reset after-reset
```

The same method works for `before-reboot` and `after-reboot`, or for different
driver variants. Use descriptive labels: a label does not perform that action.
To avoid ambiguity, use a unique label per experiment or pass exact paths.

```bash
python3 scripts/tools/hardware-diagnostics.py list
```

Use `--output-root /some/existing-or-new-directory` before the subcommand to
choose a different parent directory. Labels create unique timestamped snapshot
directories; existing snapshots are not overwritten.

## Captured information

| Group | Parameters / evidence |
| --- | --- |
| System | UEFI presence, selected DMI fields, BIOS version/date, boot options, Secure Boot, lockdown, taint, boot command line |
| SATA | Controller identity and driver; raw PCI config MAP, PCS, SCLKGC and SCLKGC2 on an Intel AHCI identity; available link attributes; AHCI module parameters |
| SATA journal | Kernel-reported effective port map and port count; observed ata2 DUMMY message |
| GPU | PCI identity and driver through existing sysfs, runtime power state before/after, loaded and on-disk Nouveau identities, module parameters |
| Existing diagnostics | N004 first/last fuse and raw temperature register samples, hwmon result if logged, existing PRIVRING and decoder firmware message counts |
| Other | CPU and ACPI temperatures, ACPI table SHA-256 values, local storage listing, boot entries and current boot journal |

The BDFs are explicitly set to the project reference laptop
(SATA 0000:00:1f.2, NVIDIA 0000:09:00.0). On a different machine absent BDFs
are reported; the tool does not automatically substitute another device.
The Intel controller-specific register offsets are recorded as raw values;
detailed bit interpretations must use the exact controller identity and
the linked research documentation.

The tool does not invoke GPU rendering, change GPU runtime policy, or request
live GPU PCI configuration reads. Existing GPU information is collected from
sysfs and the journal. Ordinary system activity may still change runtime states
during capture.

## Results

A capture creates `logs/hardware-diagnostics/<label>-<UTC timestamp>-<suffix>/`
with private file permissions:

- `parameters.tsv`: sorted parameter, observation status and value. Compare this
  file rather than diffing timestamps or unrelated inventories.
- `metadata.txt`: label, time, boot ID, kernel and privilege mode.
- `command-status.tsv`: exit status and diagnostic errors.
- `kernel-journal.log` and `hardware-journal.log`: current boot journal and
  relevant excerpt.
- `pci-ahci.txt`, `efi-boot.txt`, `storage.txt`: supplemental context when available.

`compare` prints all changed, added or missing parameters. It warns if common
reference conditions (kernel, loaded Nouveau srcversion, Secure Boot or kernel
command line) differ. Missing measurements are never interpreted as zero.

## Safety and limitations

- No register writes, firmware changes, installation, module unloading,
  initramfs update, GPU stress test or reboot.
- PCI config reads explicitly omit the assignment operator in setpci, and
  are limited to the expected Intel AHCI controller following identity checks.
- No direct MMIO, /dev/mem or debugfs access. No hardware fuse programming.
- The reported AHCI port map comes from the current kernel journal. This is
  **not** the raw, pre-driver AHCI PI value. Distinguishing firmware state
  from driver changes requires an approved early-probe diagnostic patch.
- N004 data is extracted only if the existing diagnostic module logged it.
  Raw 0x20400 values are not validated GPU temperatures. Running a different
  module will normally yield absent N004 measurements. The tool does not add
  new thermal registers or bypass the fuse gate.
- Counts cover only the available current-boot journal, not every possible
  hardware event. Temperature, power states, and counts may differ normally
  even without configuration changes.
- ACPI checksums help detect changes but are not firmware authenticity
  verification. This is not a malware detection or remediation tool.
- Some output may contain boot UUIDs, firmware details or other machine
  identifiers. Logs remain local and should be reviewed before sharing.
  The project root ignore rules exclude the generated logs directory.

## Validation

The automated test suite uses synthetic journal excerpts, mocked commands and
temporary fixture directories. It checks read-only PCI argument construction,
identity gating, missing/error handling, running-device selection, sensor
selection, journal parsing and comparison. It does not exercise real hardware
or privileged operations.
