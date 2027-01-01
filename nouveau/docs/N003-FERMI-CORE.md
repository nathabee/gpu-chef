# N003-Fermi-Core — reduced comparison profile

[Back to upstream integration](N002-N003-BUILD.md) · [Build guide](BUILD.md)

Date: 1 January 2027.

The [Fermi profile conflict](N002-N003-FERMI-UPDATE.md) motivates a smaller
comparison baseline rather than an immediate port of unrelated general
scheduler changes.

## Selection

Select 0001–0019 plus 0039, excluding 0004 (native Linux 7.0 does not
require the DKMS tarball shims). That yields 19 patches at the pinned
Twilight0 commit, all of which applied successfully in the previous
N003-Fermi preparation.

Key research patches:

| Patch | Function |
|---|---|
| 0006 | PMU hardware busy statistics in sysfs |
| 0009 | Temperature/PWM update-bit handling |
| 0010 | Fermi core and shader P-states |
| 0011 | Fermi PDAEMON/FUC3 bootstrap |
| 0012 | Resident Falcon DDR3/vblank sequence |
| 0013 | DDR3 board gating and P-state clamp |
| 0014 | VBIOS performance-table v40 memory discovery |
| 0015 | GF108 Quadro 600 DDR3-specific script |
| 0018 | Generic Fermi VBIOS DDR3 firmware execution |
| 0019 | GF119 Optimus head handling |
| 0039 | Clock telemetry |

Other selected patches supply the earlier general driver infrastructure.
A board-specific GF108 or GF119 fix is not evidence that the same path
is suitable for GF117.

## Scope and limitations

This profile intentionally omits the later Fermi/universal extensions,
including the 0043 governor, 0052 cstate debugfs, 0054 VBIOS bounds fix
and 0055–0057 backports. These omissions may remove relevant safeguards.
The profile is not the full upstream Fermi driver and must not be used on
hardware solely because it compiles.

All exclusions are logged in the variant's `series.tsv`. None of the
other N003 workspaces needs to be modified for this experiment.

The [build guide](BUILD.md#n003-fermi-core--reduced-comparison-profile)
contains the commands. The reduced profile has compiled successfully
and passed the reference ABI checks. See [validation](VALIDATION.md#n003--comparison-work)
for the evidence and [shared selector](SELECTOR.md) for the planned hardware test.
