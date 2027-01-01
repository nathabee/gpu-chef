# GPU-Chef — Nouveau / Fermi GF117

GPU-Chef investigates the performance and power-management limitations of
the NVIDIA GeForce 820M (GF117M/NVD7) under Nouveau. The goal is to develop
and validate targeted improvements without replacing the stable shared
kernel or maintaining a second complete kernel build.

## Target hardware and kernel

| Component | Reference |
|---|---|
| Test system | HP 15-r102ng |
| Dedicated GPU | NVIDIA GeForce 820M, GF117M, 1 GiB DDR3 |
| PCI ID / subsystem | `10de:1140` / `103c:2212` |
| Integrated GPU | Intel HD Graphics 4400 |
| Kernel | Build 004, `7.0.0-999-generic` |
| Graphics stack | Nouveau 1.4.2, Mesa 25.2.8 |
| Secure Boot | Enabled |

The [shared development guide](../docs/DEVELOPMENT.md) defines the kernel
source, configuration, ABI, signing infrastructure and package workflow.

## Research direction

The [project roadmap](../docs/TODO.md) defines the research priorities,
dependencies and acceptance criteria. The immediate focus is the
[original NVIDIA reference driver](docs/NVIDIA-REFERENCE.md), which provides
an independent way to investigate the board's thermal, voltage, PMU and
clock behavior. Its operation has not yet been verified on the laptop.

The detailed hardware evidence is maintained in
[GF117 thermal and VBIOS research](docs/GF117-THERMAL.md).
Keep the existing N004 development variant and use Git revisions for
targeted changes. Do not start new module variants for every diagnostic
experiment.

## Driver variants

Status as of 1 January 2027, based on the reported development and laptop tests.

| ID | Driver source | Status |
|---|---|---|
| Build 004 | Original packaged Nouveau | Stable reference |
| N001 | Unchanged Build 004 source, built separately | Signed, boot/render and rollback tested |
| N002 | [xnderv/nouveau-fix](https://github.com/xnderv/nouveau-fix) port | Signed; boot and benchmark completed |
| N003 | [Twilight0/nouveau-dkms](https://github.com/Twilight0/nouveau-dkms), full native series | Preparation stopped at patch 0036 |
| N003-Fermi | Twilight0 Fermi-oriented upstream profile | Preparation stopped at patch 0041 |
| N003-Fermi-Core | Reduced Fermi comparison profile | Signed; boot and benchmark completed |
| N004 | GPU-Chef's own GF117 diagnostic patch | Compiled, signed and boot-tested under Secure Boot; calibration diagnostics collected; full qualification pending |

These are alternative builds of the same kernel module, not independent
kernels. For exact variant names, commands, local workspace IDs and
prerequisites, use the [module build guide](docs/BUILD.md). External patch
selection and provenance are documented in the
[upstream integration guide](docs/N002-N003-BUILD.md).

## Repository layout

| Path | Purpose |
|---|---|
| `nouveau/config/` | Tracked upstream pins and variant configuration |
| `nouveau/scripts/` | Tracked preparation, build and deployment tools |
| `nouveau/tests/` | Tracked regression tests |
| `nouveau/docs/` | Technical documentation |
| `nouveau/upstream/` | Local upstream Git repositories and original NVIDIA reference archive |
| `nouveau/work/` | Local isolated source trees, headers, modules and reports |
| `nouveau/build/` | Reserved local build output area |
| [`patches/nouveau/`](../patches/nouveau/README.md) | Reviewed GPU-Chef source deltas |

Upstream repositories, proprietary reference binaries and generated workspaces are excluded from project Git.
The current module builder writes its output to the variant workspace under
`work/`, not to `build/`.

## Documentation

| Document | Responsibility |
|---|---|
| [Module build guide](docs/BUILD.md) | New developer setup, commands, outputs and failure handling |
| [Upstream integration](docs/N002-N003-BUILD.md) | Pinned sources and patch selection |
| [N002 Build 004 port](docs/N002-BUILD004-PORT.md) | Clock patch compatibility changes |
| [Fermi profile evolution](docs/N002-N003-FERMI-UPDATE.md) | Full Fermi profile selection and its conflict |
| [N003-Fermi-Core](docs/N003-FERMI-CORE.md) | Reduced profile rationale and scope |
| [N004 thermal diagnostics](docs/N004-DIAGNOSTICS.md) | Maintained local GF117 diagnostic patch |
| [GF117 thermal and VBIOS research](docs/GF117-THERMAL.md) | Measured thermal evidence, VBIOS tables and voltage-path analysis |
| [NVIDIA reference analysis](docs/NVIDIA-REFERENCE.md) | Original driver acquisition, offline inspection and runtime comparison plan |
| [N001 deployment and rollback](docs/N001-DEPLOY.md) | Original stock-only procedure and emergency recovery |
| [Shared driver selector](docs/SELECTOR.md) | Packaging the existing module builds and controlled comparison |
| [Validation and research plan](docs/VALIDATION.md) | Test evidence, known issues and outstanding work |
| [Shared patch workflow](../docs/PATCH-WORKFLOW.md) | Export and integrate reviewed source changes |

Start with the build guide on a development computer. The original
packaged driver and N001 have passed the previous boot/rollback test.
The shared selector has enabled the N002 and N003-Fermi-Core comparison
and deployment of the maintained N004 variant.
See [validation](docs/VALIDATION.md) for scores and outstanding qualification.
