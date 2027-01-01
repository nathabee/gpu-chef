# GPU-Chef — Roadmap and TODO

[Project overview](../README.md) | [Development](DEVELOPMENT.md) |
[Hardware initialization](HARDWARE-INITIALIZATION.md) |
[Nouveau](../nouveau/README.md)

Last updated: 1 January 2027.

This is the single project-level backlog. Technical evidence, procedures and
historical experiment details belong in the linked documents. A completed
build or one successful boot is not equivalent to a qualified feature.

## Current direction

Use Build 004 as the unchanged GPU-Chef baseline. Maintain N004 as the existing
local Nouveau development variant; track changes in Git, not by proliferating
temporary driver variants. Compare with the original NVIDIA driver to establish
an independent reference for GF117 hardware behavior.

SATA2 remains a parallel investigation. A separate root partition on the
existing SSD is the preferred proposed route for the reference installation
if space and recovery checks pass. It must not depend on SATA2 becoming usable.

## Priorities and dependencies

| Priority | Work package | State | Next decision / blocking condition |
|---|---|---|---|
| P0 | Preserve reference and recovery | Working / ongoing | Backups and verified fallback before storage or boot changes |
| P1 | NVIDIA 390.157 offline analysis | Active | Binary obtained; inspect symbol/section metadata and identify useful evidence |
| P1 | Legacy reference environment | Planned | Inspect SSD layout, free space and EFI boot configuration; approve backup and installation plan |
| P1 | Baseline telemetry comparison | Blocked | Original NVIDIA driver must load and expose useful observations |
| P1 | SATA2 / AHCI investigation | Active, independent | Establish port exposure and physical mapping; test compatible device |
| P2 | GF117 thermal and PWM voltage paths | Investigating | Identify valid, board-specific read paths by source and reference evidence |
| P2 | PMU and PRIVRING | Investigating | Establish valid GF117 initialization and firmware/access requirements |
| P2 | Video-decoder firmware | Open, independent | Establish correct firmware source, identity and decoder behavior |
| P3 | Core/shader reclocking | Blocked | Trusted telemetry, supported states and safe sequencing |
| P3 | DDR3 VRAM reclocking | Blocked | Separate memory-specific validation |
| P4 | Automatic performance policy | Blocked | Proven individual transitions and recovery |
| P4 | Hardware qualification and release | Open | Repeatable performance, recovery and long-duration stability evidence |

## 1. Shared kernel and reproducible workflow

- [x] Establish Build 004 and the shared ABI.
- [x] Compile stock Nouveau independently, match the reference imports and
  verify module signing, boot, accelerated rendering and return to the
  packaged original.
- [x] Build and load N002 and N003-Fermi-Core as comparison modules;
  complete their reported NVIDIA benchmarks.
- [x] Build, sign and boot N004 and its calibration-diagnostics revision.
- [x] Implement the shared driver selector and common hardware capture tool.
- [ ] Retain reproducible provenance and validated recovery for every approved
  test build; keep source patches reviewed and versioned.
- [ ] Complete the outstanding matched-condition stability matrix.

Evidence: [Nouveau validation](../nouveau/docs/VALIDATION.md),
[N004 diagnostic implementation](../nouveau/docs/N004-DIAGNOSTICS.md),
[selector](../nouveau/docs/SELECTOR.md) and
[shared diagnostics](HARDWARE-DIAGNOSTICS.md).

## 2. Original NVIDIA reference

- [x] Identify NVIDIA 390.157 and confirm that the official PCI compatibility
  list includes the exact HP subsystem.
- [x] Download the original archive, record its local SHA-256, extract without
  installing, and identify the binary kernel object.
- [x] Run a first source/symbol keyword search; it did not identify relevant
  named implementations.
- [ ] Inspect ELF sections and symbol types; determine whether useful static
  analysis is practical without spending time on unidentifiable routines.
- [ ] Inventory the current laptop SSD and boot configuration, choose a
  recoverable separate root partition or external reference system, and
  preserve all existing data and boot artifacts.
- [ ] Boot the legacy system with a compatible 5.15 kernel and original
  NVIDIA 390-series driver; verify actual GPU binding and reporting.
- [ ] Record original-driver temperature, P-states, real clock frequencies,
  GPU activity, runtime power, and any available voltage reporting.
- [ ] Test feasibility of scoped MMIO tracing under the actual security and
  kernel configuration. Compare normal initialization/idle/load observations
  against Nouveau; do not replay register writes.
- [ ] Decide which independently derived changes belong in N004.

Evidence/plan: [NVIDIA reference analysis](../nouveau/docs/NVIDIA-REFERENCE.md)
and [reference system plan](REFERENCE-SYSTEM.md).

## 3. GF117 telemetry and power management

- [x] Identify the original thermal gate, missing hwmon temperature and
  observed zero thermal-fuse reads.
- [x] Collect before/after BIOS setup-defaults evidence; no improvement to the
  fuse gate was observed.
- [x] Obtain and inspect the board's cached VBIOS and its P-state/voltage
  tables; identify the PWM-versus-GPIO voltage path mismatch.
- [x] Verify that the existing voltage initialization logs a nonzero speedo
  value but cannot identify the current voltage.
- [ ] Establish whether a valid GPU temperature exists on this board and how
  the original driver obtains it. Do not equate CPU/ACPI temperature or a
  plausible raw GPU register with a calibrated die temperature.
- [ ] Identify the actual PWM route and supported means of reading the
  programmed voltage; distinguish a calculated setpoint from measured
  electrical voltage. Do not import GK104 register accesses blindly.
- [ ] Determine the real core, shader and memory clocks in idle and load.
- [ ] Trace GF117 PMU/PDAEMON initialization and its hardware/firmware
  prerequisites, and investigate existing PRIVRING access errors.
- [ ] Assess the independently missing video-decoder firmware; do not confuse
  this with the PMU firmware.
- [ ] Only after the evidence and safety gates are met, implement and validate
  one controlled core/shader transition within supported VBIOS operating states.
- [ ] Validate DDR3 memory transitions separately, then consider automatic
  state selection.

Evidence: [GF117 thermal and VBIOS research](../nouveau/docs/GF117-THERMAL.md).
The [Nouveau validation criteria](../nouveau/docs/VALIDATION.md#research-and-release-criteria)
define the progression gates. No voltage changes or clock-changing experiments
are approved at the current stage.

## 4. SATA2, AHCI and platform firmware

- [x] Identify the controller, record the effective port map and reproduce
  the DUMMY second-port observation across multiple kernels.
- [x] Remove the problematic optical drive and record the board configuration.
- [x] Collect before/after BIOS setup-defaults snapshots. The observed PCS
  and effective port map remained unchanged.
- [ ] Confirm exact controller and physical connector-to-port mapping.
- [ ] Distinguish initial firmware-supplied CAP/PI from the effective Linux
  port map after quirks; review the existing AHCI probe path.
- [ ] Test a known-good compatible drive with the proper Slimline SATA
  caddy, without assuming that inserting it will expose the unavailable port.
- [ ] Compare historical Linux behavior and any reliable OEM hardware evidence.
- [ ] Determine whether the limitation is firmware policy, driver handling,
  physical connection or failed hardware before proposing a correction.
- [ ] If the second port becomes usable, validate detection, link stability,
  non-destructive storage tests and suspend/reboot behavior before trusting it
  with data.

Evidence and register definitions: [Hardware initialization](HARDWARE-INITIALIZATION.md).
Current snapshots: [Hardware diagnostics](HARDWARE-DIAGNOSTICS.md).
No forced port map, blind MMIO writes or firmware flash.

## 5. Qualification and release

- [ ] Agree on reproducible benchmark conditions (same rendering mode,
  resolution, Mesa version, power state, background load and hardware).
- [ ] Record multiple runs of original Build 004 and the maintained local
  variant; compare performance, temperature, runtime power and errors.
- [ ] Verify Intel and NVIDIA acceleration, Secure Boot acceptance and
  rollback after each candidate change.
- [ ] Verify shutdown, reboot, runtime suspend/resume and system
  suspend/resume; collect extended stability results.
- [ ] Review all source patches, documentation, reproducibility and remaining
  limitations before naming a validated public release.

## Working rules

- Preserve Build 004 and independent recovery; no unexplained changes to the
  shared kernel, boot trust or firmware.
- One local maintained Nouveau variant, Git revisions and focused commits.
- No proprietary binary files, raw traces, ROM dumps, personal identifiers,
  secrets or generated packages in the public repository.
- Unknown or inaccessible values are not zero. Distinguish observations,
  interpretations and hypotheses.
- Update this page when a milestone changes, not for each individual log line.
  Link the relevant technical record instead of duplicating its content.
