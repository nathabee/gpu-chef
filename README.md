# GPU-Chef

![Status](https://img.shields.io/badge/STATUS-IN_DEVELOPMENT-E67E22?style=for-the-badge)
![Linux Kernel](https://img.shields.io/badge/LINUX-KERNEL_7.0-34495E?style=for-the-badge)
![Nouveau](https://img.shields.io/badge/NOUVEAU-FERMI-76B900?style=for-the-badge)

GPU-Chef is an experimental Linux kernel and hardware engineering project.
It investigates graphics performance, power management and platform
initialization on an older HP notebook, with the aim of maintaining usable
hardware through reproducible, narrowly scoped driver improvements.

The project includes isolated Nouveau/Fermi module development, storage and
firmware diagnostics, signed kernel deployment and repeatable benchmarks.

**Reference:** Build 004, Linux `7.0.0-999-generic`.
**Workflow version:** 0.2.0 (30 December 2026).
**Research status:** 1 January 2027.

> [!IMPORTANT]
> This is a research project, not a fully qualified kernel or graphics-driver
> release. Build 004 is the working reference. Experimental builds must not
> be treated as safe for unrestricted hardware use.

## Reference platform

| Component | Hardware |
|---|---|
| Notebook | HP 15-r102ng (K1H38EA#ABD) |
| CPU / integrated graphics | Intel Core i3-4005U / HD Graphics 4400 |
| Discrete graphics | NVIDIA GeForce 820M, GF117M, 1 GiB DDR3 |
| NVIDIA PCI ID / subsystem | `10de:1140` / `103c:2212` |
| Primary storage | Acer SA100 480 GB SSD |
| System | Xubuntu 24.04.5 LTS, Secure Boot enabled |

See the [hardware initialization report](docs/HARDWARE-INITIALIZATION.md)
for full platform details and register evidence.

## Goals and current progress

| Work area | Status | Current obstacle or next step |
|---|---|---|
| Shared kernel and deployment | Working reference | Preserve Build 004 and its rollback path |
| Nouveau module workflow | Demonstrated | Maintain the selector, signed modules and reproducible patches |
| Fermi performance | Research | No default-settings gain demonstrated by the external comparison drivers |
| GF117 thermal and voltage management | Investigating | Validate the actual sensor and PWM voltage-control paths |
| NVIDIA reference driver | Offline analysis started | Obtain a working proprietary-driver reference and comparable observations |
| PMU and GPU/core/shader reclocking | Blocked | Establish telemetry, valid operating states and safe transition sequencing |
| DDR3 VRAM reclocking | Blocked | Validate the GPU's memory-specific initialization, firmware and timings separately |
| SATA2 / optical-drive connector | Investigating | Second port reported as DUMMY; distinguish firmware, driver and hardware causes |
| Historical Linux comparison | Planned | Prepare an isolated reference boot without depending on SATA2 |

**The [project roadmap and TODO list](docs/TODO.md) is the authoritative
place for priorities, unresolved tasks, dependencies and acceptance criteria.**
The table above is a concise project overview, not a second task list.

## Research approach

Keep one maintained GPU-Chef kernel reference. Build alternative Nouveau
modules against that same ABI; retain upstream fixes only after review.
N001, N002 and N003-Fermi-Core are comparison builds. N004 is the existing
GPU-Chef development variant, maintained through Git revisions rather than
a new named variant for every experiment.

The original NVIDIA 390.157 driver is an independent research reference, not
another GPU-Chef module. A separate compatible Linux environment is planned
for observing its behavior on the same hardware. The comparison must not
depend on the unresolved SATA2 port.

Do not force expected register values, bypass sensor validity gates, flash
firmware, or enable unsupported voltage/clock changes. Build success and
signature acceptance do not establish hardware safety.

## Documentation

| Document | Purpose |
|---|---|
| [Roadmap and TODO](docs/TODO.md) | Goals, priorities, blockers and next steps |
| [Development guide](docs/DEVELOPMENT.md) | Kernel source, build, signing and deployment |
| [Laptop guide](docs/LAPTOP.md) | Installation, rollback, Secure Boot and benchmarks |
| [Patch workflow](docs/PATCH-WORKFLOW.md) | Reproducible source changes and export |
| [Hardware initialization](docs/HARDWARE-INITIALIZATION.md) | SATA/AHCI, BIOS, EC and ACPI investigation |
| [Hardware diagnostics](docs/HARDWARE-DIAGNOSTICS.md) | Shared read-only capture and comparison tool |
| [Reference test environment](docs/REFERENCE-SYSTEM.md) | Planned legacy Linux comparison and dual-boot safeguards |
| [Nouveau development](nouveau/README.md) | Module variants and Fermi-specific documentation |
| [NVIDIA reference analysis](nouveau/docs/NVIDIA-REFERENCE.md) | Original driver, binary inspection and planned behavior comparison |
| [Validation](docs/VALIDATION.md) | Shared infrastructure test history and links to hardware evidence |
| [Initial build history](docs/HISTORY-initial-build.md) | Historical records, not current procedures |

## Developer quick check

After preparing the pinned reference as described in the development guide,
run these checks from the repository root:

```bash
./scripts/prepare.sh --check
./scripts/build.sh --check
./scripts/test.sh build004
./scripts/deploy.sh --check build004
```

These are checks, not a complete build or installation workflow. For module
development, use the [Nouveau build guide](nouveau/docs/BUILD.md).

## Repository layout

```text
gpu-chef/
├── docs/                 # Shared workflow, platform research and roadmap
├── scripts/              # Development-PC tools
│   ├── lib/              # Shared kernel reference and helpers
│   ├── deploy/           # Tools delivered to the laptop
│   ├── tools/            # General diagnostics
│   └── tests/            # Shared tool tests
├── nouveau/
│   ├── config/           # Pinned external sources
│   ├── docs/             # Fermi and module research
│   ├── scripts/          # Isolated module preparation and build
│   │   └── deploy/       # Driver selection and verification tools
│   ├── tests/            # Module-tool regression tests
│   ├── upstream/         # Local external source/reference packages
│   └── work/             # Local isolated source trees and build artifacts
├── patches/
│   ├── kernel/           # Reviewed kernel source deltas
│   └── nouveau/          # Reviewed local Nouveau deltas
└── deploy/
    └── gpu-chef/         # USB-ready deployment tree (generated locally)
        └── nouveau/      # Signed selector/module payloads
```

The root repository tracks scripts, documentation, tests, pinned references
and reviewed source patches. Kernel worktrees, external driver packages,
proprietary binaries, generated modules, deployment bundles, raw hardware
logs and backups remain local. Private signing keys are never committed or
included in a deployment.
