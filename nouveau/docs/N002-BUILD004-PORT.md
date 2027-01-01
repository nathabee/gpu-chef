# N002 — Build 004 clock patch compatibility port

[Back to upstream integration](N002-N003-BUILD.md) · [Build guide](BUILD.md)

Date: 1 January 2027. The upstream commit and series are recorded in the
[upstream integration guide](N002-N003-BUILD.md#n002--nouveau-fix).

## Original conflict

The five preliminary corrections applied successfully, but the
instrumented clock patch failed in `nvkm/subdev/clk/base.c`.

Build 004 already uses a separate local `int err` when lowering voltage
and fan speed, preserving the return value of the preceding clock
programming operation. The upstream patch expects the older form
using `ret`.

## Compatibility port

The first adaptation (v1) adjusted the old-side hunk context for that
error-handling difference without changing the new-side lines. The
remaining patch then failed in the P-state validation code.

Inspection confirmed that Build 004 already contains the postimages of
two P-state validation hunks. The v2 adaptation, implemented in
`nouveau/scripts/lib/port-n002-clock.py`:

- Retains the v1 error-handling context adaptation.
- Verifies both exact P-state postimages against the source and performs
  strict indexed reverse-application checks.
- Removes only those two already-implemented hunks, adjusting the
  affected old-side coordinates.
- Preserves the original upstream patch and records the derived patch
  and hashes.

The complete derived patch must still pass strict forward checks. No
fuzzy application, rejected hunks or uncontrolled partial patching is
accepted.

## Historical resume procedure

Resume is supported only for the specific incomplete N002 workspace with a
clean tree, the correct source and upstream pin, exactly six commits
(the reference driver plus the five preliminary fixes), and the expected
patch history and patch bytes.

For that state only, from the repository root:

```bash
./nouveau/scripts/prepare.sh nouveau-fix --resume
```

After successful preparation, follow the normal compilation step in the
[build guide](BUILD.md#n002--nouveau-fix). Fresh N002 preparation includes
the same v2 logic automatically.

The actual N002 workspace has already progressed beyond this historical
resume point. Do not use the command again for the completed build.

## Verification

The port was tested on synthetic fixtures before being applied on the
development computer. The real source accepted the v2 adaptation and
the two subsequent experimental patch groups. See
[N002 build results](VALIDATION.md#n002--experimental-build) for the
subsequent compilation and ABI evidence.
