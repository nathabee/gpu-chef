# GPU-Chef — NVIDIA GF117 reference-driver investigation

[Nouveau overview](../README.md) | [Project TODO](../../docs/TODO.md) |
[Reference-system plan](../../docs/REFERENCE-SYSTEM.md) |
[GF117 thermal and VBIOS findings](GF117-THERMAL.md)

Status: offline inspection started, 1 January 2027. The proprietary driver
has not yet been loaded on the laptop for this investigation.

## Purpose

Existing Nouveau variants have demonstrated boot and rendering, but no
default-settings performance improvement has been established. The next step
is to obtain an independent reference for how the same physical GPU is
initialized and operated rather than continue inferring hardware behavior
from incomplete Nouveau implementations alone.

The target is the HP GeForce 820M (GF117/NVD7), PCI ID `10de:1140`,
subsystem `103c:2212`. NVIDIA's
[390.157 supported-chip list](https://download.nvidia.com/XFree86/Linux-x86_64/390.157/README/supportedchips.html)
contains this exact device/subsystem combination. This establishes advertised
compatibility, not proven operation on the current Optimus configuration.

Keep all proprietary material and raw analysis artifacts local. Consult the
package license and applicable requirements before undertaking binary analysis
or sharing anything beyond independent observations. GPU-Chef's public patches
must be independently developed, reviewable source changes; do not copy
proprietary implementations into Nouveau.

## Acquired reference

| Item | Recorded value |
|---|---|
| NVIDIA release | 390.157, Linux x86_64 |
| Archive | `NVIDIA-Linux-x86_64-390.157-no-compat32.run` |
| Source | [Official NVIDIA archive](https://download.nvidia.com/XFree86/Linux-x86_64/390.157/) |
| Local SHA-256 | `162317a49aa5a521eb888ec12119bfe5a45cec4e8653efc575a2d04fb05bf581` |
| Archive extraction | Completed; embedded integrity check reported OK |
| Local path | `nouveau/upstream/nvidia-390.157/` |
| Public Git | Excluded by the existing root ignore rules |

The SHA-256 is the project's recorded local download hash, not an independently
authenticated vendor checksum. The archive was extracted without installing
or executing the GPU driver.

To reproduce the acquisition on the development PC, if the package is not
already present:

```bash
cd ~/coding/github/gpu-chef
mkdir -p nouveau/upstream/nvidia-390.157
cd nouveau/upstream/nvidia-390.157

wget https://download.nvidia.com/XFree86/Linux-x86_64/390.157/NVIDIA-Linux-x86_64-390.157-no-compat32.run
sha256sum NVIDIA-Linux-x86_64-390.157-no-compat32.run
sh NVIDIA-Linux-x86_64-390.157-no-compat32.run --extract-only
```

No sudo or driver installation. The existing external package remains outside
Git and USB deployment. Verify with `git check-ignore -v nouveau/upstream/nvidia-390.157`
from the repository root.

## Initial inspection results

| Component | Observation |
|---|---|
| `kernel/nvidia/nv-kernel.o_binary` | Approximately 21 MiB; ELF64 little-endian x86-64 relocatable object, reported not stripped; 15 ELF sections |
| `kernel/nvidia-modeset/nv-modeset-kernel.o_binary` | Approximately 1.4 MiB; ELF64 x86-64 relocatable, reported not stripped |
| Kernel interface C/headers | Keyword search for GF117, PWM, speedo, NVVDD and reclock returned no lines |
| `nm --defined-only` on GPU kernel object | Keyword filter for PWM, voltage, therm, GPIO, P-state, PMU, GF117, clock and speedo returned no lines |

The absence of matching symbol names is not proof that the functionality is
absent. A relocatable object can contain a symbol table without meaningful
internal names. The kernel-facing C code and the proprietary resource-manager
binary are different parts of the driver, and ELF64 x86-64 describes host code,
not the GPU's embedded firmware architecture.

## Next offline analysis

Inspect the structure, available symbol types and diagnostics before attempting
large-scale disassembly. On the development PC, from the repository root:

```bash
NV=nouveau/upstream/nvidia-390.157/NVIDIA-Linux-x86_64-390.157-no-compat32
OBJ="$NV/kernel/nvidia/nv-kernel.o_binary"

test -f "$OBJ" && file "$OBJ"
readelf -SW "$OBJ"
readelf -sW "$OBJ" | awk 'NF >= 8 && $1 ~ /^[0-9]+:$/ { count[$4]++ }
    END { for (t in count) print t, count[t] }' | sort
nm --defined-only "$OBJ" | wc -l
nm --defined-only "$OBJ" | head -40
nm -u "$OBJ" | head -40
```

These tools inspect the object only. The bounded symbol sample helps determine
whether meaningful names exist or the earlier keyword search was uninformative.
If useful names, diagnostics or identifiable access wrappers exist, assess
whether focused static disassembly can establish a concrete hardware question.
Do not start a blind search for every matching numeric constant: constants
can be data, instructions, unrelated device paths or unused branches.
If static inspection is inconclusive, prioritize functional observation over
an open-ended decompilation exercise.

## Technical questions to answer

| Subject | What is already known | Evidence to obtain from the reference |
|---|---|---|
| Temperature | Nouveau's existing G84 validity gate rejects the observed thermal fuse and hides GPU temperature | Whether a useful GPU temperature is reported; identify the real sensor path and initialization |
| Voltage control | The HP board VBIOS indicates PWM; the GF117 Nouveau backend uses GPIO VID callbacks; its current voltage is unknown | Actual control route, initialization and programmed setpoint if observable; do not treat a setpoint as measured rail voltage |
| GPU clocks | VBIOS performance states exist; actual Nouveau clocks and transition safety are not established | Real idle/load core, shader and memory clocks; automatically selected states and transition behavior |
| PMU/PDAEMON | No GF117 PMU assignment in the reference Nouveau device table | Original driver's firmware/initialization and whether the relevant engine is used |
| PRIVRING | Access errors existed before the experimental variants | Whether equivalent normal initialization produces observable access to the relevant blocks |
| DDR3 memory | Board-specific implementation remains unvalidated | Actual supported memory state behavior, independently of core reclocking |

Detailed VBIOS values, thermal measurements and source-path evidence remain
in [GF117-THERMAL.md](GF117-THERMAL.md).

The GK104 PWM implementation is not proof of the GF117 register map. Even
the GPIO PWM candidate addresses observed in the VBIOS are not proof that
the corresponding script executes or that those registers are accessible.
The earlier N002 probe reported failed accesses for candidate registers
and acknowledged bus-error state; do not transplant its probing routine or
suppress hardware faults to obtain a value.

## Runtime comparison (planned)

Prepare the [separate reference Linux environment](../../docs/REFERENCE-SYSTEM.md)
first. Start with standard driver operation and read-only reporting such as
the supplied `nvidia-smi`/NVIDIA settings interfaces when supported. Record
unsupported fields rather than substituting invented values. Establish the
GPU's actual identity and bound driver, normal idle behavior and a short,
controlled workload only after safe baseline operation is verified.

If MMIO tracing is supported and approved in the installed environment:

- Record the kernel, driver version, exact GPU/subsystem, firmware identity,
  security state, boot ID and workload.
- Use scoped tracing of normal driver initialization and operating behavior;
  record and check lost events. A trace can perturb timing and may not see
  GPU-firmware-internal transactions.
- Analyze recorded accesses with documented registers and the Envytools
  database (for example `demmio`); correlate with VBIOS and independently
  maintained Nouveau code.
- Record precisely which findings are observations and which are candidate
  interpretations. Do not replay captured writes, change voltage, force
  performance states, or bypass security or thermal controls.
- Compare appropriate Nouveau measurements under matched conditions where
  possible. A different OS/kernel/userspace is a confounder for raw
  performance comparisons.

MMIOTrace availability and visibility under the actual Secure Boot/lockdown
configuration are not established. The original driver itself performs normal
hardware initialization; runtime observation is not the same as a passive
offline analysis or a guarantee of harmless operation.

## Integration and acceptance

Only a specific, supported and independently understood finding should lead
to a reviewed GPU-Chef change. Keep the existing N004 development variant and
track its revisions with Git. Do not create a new named module for each
diagnostic step.

Maintain the Build 004 ABI, signature checks and rollback. Validate that any
added telemetry is correct before policy changes. Reclocking and voltage
adjustment remain unapproved until the
[existing release gates](VALIDATION.md#research-and-release-criteria) are met.

## References

- [NVIDIA 390.157 README](https://download.nvidia.com/XFree86/Linux-x86_64/390.157/README/index.html)
- [NVIDIA archive extraction and interface source FAQ](https://download.nvidia.com/XFree86/Linux-x86_64/390.157/README/faq.html)
- [NVIDIA Optimus limitations](https://download.nvidia.com/XFree86/Linux-x86_64/390.157/README/optimus.html)
- [Linux kernel MMIOTrace documentation](https://docs.kernel.org/6.2/trace/mmiotrace.html)
- [Nouveau MMIOTrace guide](https://nouveau.freedesktop.org/MmioTrace.html)
- [Envytools](https://github.com/envytools/envytools)
- [NVIDIA open GPU kernel modules](https://github.com/NVIDIA/open-gpu-kernel-modules) — modern Turing-and-later driver source, not a replacement for the legacy Fermi implementation.
