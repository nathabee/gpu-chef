# Fermi profile evolution

[Back to upstream integration](N002-N003-BUILD.md) · [Build guide](BUILD.md)

Date: 1 January 2027.

The initial N002 clock-port update delivered the v2 compatibility fix
described in [N002 Build 004 port](N002-BUILD004-PORT.md), alongside a new
N003 architecture-oriented selection. This page records the latter.

## N003-Fermi

Rather than porting changes for unrelated GPU generations immediately,
GPU-Chef follows the pinned upstream
[matrix builder](https://github.com/Twilight0/nouveau-dkms/blob/4e0e7702b55de75100bde2c944cef90219ec223b/tools/nouveau-matrix-builder.py)
classification for Fermi, universal and universal_ext patch groups:

- 0001–0019
- 0039–0044
- 0051–0057

Patches retain their canonical series order. Applying the native Linux 7.0
exclusions defined in the [integration guide](N002-N003-BUILD.md#n003--nouveau-dkms)
leaves 30 selected patches at the pinned commit. The profile includes
general driver changes as well as Fermi-specific functionality.

## Observed conflict

The profile applied the initial Fermi group and 0039 clock telemetry, then
stopped at `0041-drm-nouveau-ucopy-ownership.patch` in scheduler,
execution and virtual-memory management source files.

Patch 0041 changes ownership of userspace-derived synchronization data
associated with scheduler jobs and VM_BIND/EXEC operations. It is not
directly required to evaluate the initial Fermi clock and PMU changes.
Its preparation conflict has not been resolved, and omitting it from a
different profile does not make the original profile complete.

The failed workspace is retained for later analysis. The next comparison
uses a deliberately reduced [N003-Fermi-Core](N003-FERMI-CORE.md) profile.
