# External Nouveau sources and patch integration

[Back to Nouveau overview](../README.md) · [Build guide](BUILD.md)

This document records the selection of third-party source changes, not
the commands for compiling them. The canonical pins are in
[`variants.conf`](../config/variants.conf).

## Upstream provenance

| Variant family | Repository | Pinned commit |
|---|---|---|
| N002 | [xnderv/nouveau-fix](https://github.com/xnderv/nouveau-fix) | `db03465fabfd85837ada2a5646d36dbeda03590d` |
| N003 | [Twilight0/nouveau-dkms](https://github.com/Twilight0/nouveau-dkms) | `4e0e7702b55de75100bde2c944cef90219ec223b` |

Preparation retrieves the selected commit into the local repositories
`nouveau/upstream/nouveau-fix/` and `nouveau/upstream/nouveau-dkms/`.
All N003 profiles share the latter repository. The scripts fetch only the
pinned commit (shallow, if missing) and read patch bytes from Git objects,
not from any potentially edited working checkout.

A freshly fetched upstream repository need not contain checked-out files.
For inspection, use Git directly, for example:

```bash
git -C nouveau/upstream/nouveau-dkms show \
    4e0e7702b55de75100bde2c944cef90219ec223b:docs/TODO.md
```

## N002 — nouveau-fix

Selection follows the upstream
[tester series](https://github.com/xnderv/nouveau-fix/blob/db03465fabfd85837ada2a5646d36dbeda03590d/lab/apply-tester-series.sh).

The five preliminary corrections are:

| Upstream patch (under `docs/upstream/`) | Purpose |
|---|---|
| `v2-0001-drm-nouveau-idle-channel-before-engobj-dtor.patch` | Idle channel before engine-object destruction |
| `v3-0001-drm-nouveau-therm-nv50-mask-pwm-update-bit.patch` | NV50 PWM update-bit handling |
| `v3-0002-drm-nouveau-therm-gf119-mask-pwm-update-bit.patch` | GF119 PWM update-bit handling |
| `v1-0001-drm-nouveau-pmu-propagate-memx-send-errors.patch` | Propagate PMU MEMX send errors |
| `v1-0002-drm-nouveau-fb-propagate-gf100-ram-exec-errors.patch` | Propagate GF100 RAM execution errors |

The experimental groups follow in order:

| Upstream patch | Research area |
|---|---|
| `lab/0002-LAB-fermi-reclock-instrumented.patch` | Clock/voltage control and instrumentation |
| `patches/0004-LAB-pmu-perf-load.patch` | PMU performance/load support |
| `lab/0007-LAB-fermi-memory-reclock.patch` | VRAM reclocking |

The unversioned clock patch is selected for Linux 7.0, with a specific
[Build 004 compatibility adaptation](N002-BUILD004-PORT.md). The 7.2 and
7.3 alternatives are not tried automatically.

Only permitted backports can be recorded as already present after an
exact reverse check. Experimental changes must apply forward. Patch
application is limited to Nouveau paths.

## N003 — nouveau-dkms

The full native series follows upstream
[patches/series](https://github.com/Twilight0/nouveau-dkms/blob/4e0e7702b55de75100bde2c944cef90219ec223b/patches/series)
and the native Linux 7.0 exclusions in the
[kernel matrix](https://github.com/Twilight0/nouveau-dkms/blob/4e0e7702b55de75100bde2c944cef90219ec223b/testing/test-kernel-matrix.sh):

- 0004: DKMS tarball-specific compatibility shims.
- 0034 and 0035: older-kernel backports.
- 0042: pre-7.0 allocation API compatibility.

This is a native port onto our Ubuntu source, not a build of the external
DKMS tarball. The full series includes patches for other GPU generations.
Its preparation stopped at patch 0036 (UVMM compression-page changes),
after the initial Fermi patch group had applied.

The architecture-oriented selection and its remaining issue are documented
in [Fermi profile evolution](N002-N003-FERMI-UPDATE.md); the smaller profile
is in [N003-Fermi-Core](N003-FERMI-CORE.md).

### Research references for GF117

Twilight0 documents Fermi PMU and reclocking work in
[TODO.md](https://github.com/Twilight0/nouveau-dkms/blob/4e0e7702b55de75100bde2c944cef90219ec223b/docs/TODO.md)
and
[NOUVEAU_FIX_AUDIT_AND_FERMI_FINDINGS.md](https://github.com/Twilight0/nouveau-dkms/blob/4e0e7702b55de75100bde2c944cef90219ec223b/docs/research/NOUVEAU_FIX_AUDIT_AND_FERMI_FINDINGS.md).
These are research inputs, not evidence that the HP GF117 device has been
validated by either upstream project.
