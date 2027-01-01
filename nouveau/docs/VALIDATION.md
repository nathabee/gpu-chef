# Validation and research plan

[Back to Nouveau overview](../README.md)

Last updated: 1 January 2027. This page separates observed test results
from open tasks. The build and deployment guides describe procedures;
this page records the evidence.

## N001 — hardware validation

The unchanged source was built separately in approximately three minutes.
The stock build matched the reference vermagic, 670 imported symbol CRCs,
aliases and dependencies. The deployment check matched all 1,308 tracked
Nouveau source blobs. The stripped module was signed with SHA-512 and
its CMS signature verified against the existing public certificate.

The HP laptop was booted first with the signed external module and then
with the packaged original restored.

| Observation | Original Build 004 | N001 |
|---|---|---|
| Kernel release | `7.0.0-999-generic` | Same |
| Running srcversion | `043030EC8CCFC3FF1D2B4CC` | `D0A678E47FEDAB1C74C4456` |
| Secure Boot | Enabled | Enabled |
| Kernel lockdown | Integrity | Integrity |
| Kernel taint | 0 | 4096 (out-of-tree module) |
| NVIDIA renderer | NVD7, accelerated | NVD7, accelerated |
| Intel renderer | HD Graphics 4400, accelerated | HD Graphics 4400, accelerated |
| NVIDIA VRAM | 1024 MiB detected by DRM | 1024 MiB detected by DRM |

The rollback was verified after reboot: the reference srcversion and
packaged module path were restored, the managed override was absent,
taint returned to 0 and Secure Boot remained enabled.

This validates the first signed module boot and driver selection/rollback
cycle on the reference hardware. A complete suspend, shutdown, energy and
long-duration stability matrix has not yet been reported for N001.

### Performance reference

glmark2 2023.01, 1280 × 720, SSD, NVIDIA PRIME offloading.
The original scores below were reported using off-screen rendering; N001
and N002 logs explicitly report windowed rendering. The exact mode of the
N003-Fermi-Core full run should be confirmed from its saved log. Do not
interpret scores across different modes as a controlled comparison.

| Driver | Reported complete benchmark scores |
|---|---|
| Original, gpu-manager masked | 402, 409, 393 (mean 401.3) |
| N001, gpu-manager masked | 387 (one run; windowed) |
| N002, gpu-manager masked | 386 (one run; windowed) |
| N003-Fermi-Core, gpu-manager masked | 398 (one run; rendering mode not confirmed here) |

No controlled evidence of a default-settings performance gain has been
established. Single-run differences and mixed rendering modes do not
establish a regression or gain; repeated, matched-condition runs are needed.

Use the existing shared [benchmark and validation infrastructure](../../docs/VALIDATION.md).
For the corresponding laptop benchmark command, from `~/gpu-chef`:

```bash
bash scripts/benchmark.sh gpu-nvidia ssd "N001-stock-$(date +%Y%m%d-%H%M%S)"
```

Use a label reflecting the actually loaded driver; for the original
reference use `Build004-original` instead of `N001-stock`.

## N002 — experimental build

The real Build 004 source accepted the complete N002 series with the
[documented clock port](N002-BUILD004-PORT.md). The resulting source delta
touched 22 files: 14,456 insertions and 809 deletions.

The development computer reported:

| Check | Result |
|---|---|
| Module build | Successful, 2 min 42 s |
| Imported symbol CRCs | 679 verified against Build 004 |
| New / removed imports | 9 / 0 |
| Aliases and dependencies | Unchanged |
| ELF version sections and BTF | Verified by build script |
| Raw nouveau.ko | Approximately 242 MiB including debug data |
| Signing and installation | Signed; selected and booted |
| Hardware validation | NVIDIA accelerated rendering and complete benchmark; full qualification pending |

The nine new imports are `__msecs_to_jiffies`,
`cancel_delayed_work_sync`, `delayed_work_timer_fn`, `kstrtouint`,
`param_ops_uint`, `pcie_capability_read_word`, `queue_delayed_work_on`,
`schedule_timeout` and `timer_init_key`.

A valid build is not evidence that PMU initialization, default clock
selection or VRAM reclocking is safe on GF117.

## N003 — comparison work

The full and Fermi-oriented preparations stopped at the conflicts
documented in [upstream integration](N002-N003-BUILD.md#n003--nouveau-dkms)
and [Fermi profile evolution](N002-N003-FERMI-UPDATE.md#observed-conflict).
The reduced [N003-Fermi-Core](N003-FERMI-CORE.md) selection was prepared
and compiled successfully on the development computer.

| Check | Result |
|---|---|
| Module build | Successful, 2 min 52 s |
| Imported symbol CRCs | 682 verified against Build 004 |
| New / removed imports | 13 / 1 |
| Aliases and dependencies | Unchanged |
| ELF version sections and BTF | Verified by build script |
| Raw nouveau.ko | Approximately 241 MiB including debug data |
| Signing and hardware validation | Signed; boot, both accelerated renderers and complete NVIDIA benchmark; full qualification pending |

Local source inspection confirmed that the GF106M voltage-ID override
is gated to the Dell-specific quirk, not GF117. Default performance
requests are disabled and NvFermiMemReclock defaults to false. The
clock initialization still has a PCIe link setup path, so this is not
a strictly read-only module. GF117 PMU assignment is absent in both
external variants.

The [shared selector](SELECTOR.md) has enabled both comparison modules to
boot and render on the laptop. N001 rollback was previously demonstrated;
full stability and rollback qualification for the experimental variants is
still pending.

## N004 — maintained GPU-Chef diagnostics

The initial N004 and later calibration revision were compiled, checked against
the same 670 imported symbol CRCs, signed and booted under Secure Boot.
Details and the active revision's identity are recorded in
[N004 diagnostics](N004-DIAGNOSTICS.md); observations are in
[GF117 thermal and VBIOS findings](GF117-THERMAL.md).
No thermal calibration, PWM voltage-control or reclocking correction is
qualified by these tests.

## Known existing issues

The following were reported with the original driver as well as N001:

- PRIVRING MMIO write faults, including at address `6013d4`. The write fault
  `badf1001` at `50405c` was found in the pre-N003 journal; N002 also reports
  a read fault at that address.
- Missing `nouveau/nvd7_fuc084` and `nouveau/nvd7_fuc084d` firmware,
  preventing initialization of the corresponding hardware video-decoder
  engine.
- Missing VBIOS TMDS table and no compatible CRTC/size for the NVIDIA
  device.

These observations are not newly identified N001 regressions. The
video-decoder firmware issue is separate from the PMU firmware research.

On the reference system, PCIe remained at 2.5 GT/s x4 under graphics
load. No link-bandwidth saturation has been established. The NVIDIA
runtime-PM status becomes active during rendering, but direct NVIDIA
temperature sensors were not exposed through hwmon during the initial
tests. CPU and ACPI temperatures cannot be treated as GPU die
temperature. Secure Boot lockdown prevented reading the original
debugfs P-state interface.

## Research and release criteria

Record measured results, not just advertised hardware capabilities.
The following gates define the next experimental steps.

| Stage | Required evidence before proceeding |
|---|---|
| 1. Reference telemetry | VBIOS P-states; measured core, shader and memory clocks; reliable GPU temperature and runtime power-state observations |
| 2. Source audit | Review the GF117 PMU mapping, firmware generation and initialization paths; identify board-specific assumptions and default behavior in each variant |
| 3. Diagnostic module | Expose reviewed read-only telemetry without changing clocks, voltage or memory timings; preserve Secure Boot |
| 4. Core/shader reclocking | Establish permitted states, voltage/thermal limits, safe sequencing, error handling and rollback before any controlled transition |
| 5. VRAM reclocking | Validate GF117 DDR3-specific firmware, memory timing and display-idle requirements independently of core clock transitions |
| 6. Dynamic power management | Validate automatic performance policy only after the individual transitions and recovery mechanisms are reliable |
| 7. Hardware qualification | Signed module accepted at boot; both accelerated renderers; matched repeat benchmarks, performance counters, temperatures, energy, runtime PM, suspend/resume, reboot, shutdown and return to the original module |

At each stage record the exact variant, source commit, module hash,
kernel release, test configuration and observed errors. If temperature
or voltage behavior cannot be assessed, do not approve clock-changing
experiments.

The current research priority is the
[original NVIDIA reference investigation](NVIDIA-REFERENCE.md), as tracked
in the [project roadmap](../../docs/TODO.md).
Return to the original driver after comparison. No experimental variant has
yet passed the hardware release criteria.
