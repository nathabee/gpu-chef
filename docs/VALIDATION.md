# GPU-Chef — Shared infrastructure validation

[Project overview](../README.md) | [Roadmap](TODO.md)

## Initial workflow verification (30 December 2026)

This section preserves the original 0.2.0 script-validation record. The
checks were performed with the project scripts supplied at that time,
using synthetic fixtures rather than access to the development PC.

Successfully checked:

- Shell syntax with `bash -n`.
- `prepare.sh --check` and `build.sh --check` against a synthetic
  local kernel repository.
- Protection against preparation with existing `debian/build` artifacts.
- The clean script does not delete the build directory.
- `test.sh` and `deploy.sh --check` with synthetic DEB packages.
- `deploy.sh --create` builds the USB folder structure and executable
  laptop scripts.
- A second deployment retains the previous deployment and logs in an archive.
- SHA-256 verification rejects a modified file.
- Root ignore policy excludes example keys, kernel sources, generated
  packages and local data, deployment and Nouveau upstream directories.

The initial checks did not verify the actual historical Launchpad ref,
real Build 004 capture, full kernel compilation, Ubuntu package repacking,
real signing, Secure Boot/MOK enrollment, hardware tests or independent module
compilation. No binary test package, certificate or key was included in
that initial update.

The four original laptop analysis scripts were retained; the original build
and signing logic was preserved while adding validation and output paths.
Use check mode before real build or installation actions.

## Subsequent evidence

The initial limitations above are historical, not a statement that no real
tests have since been performed.

- [Nouveau validation](../nouveau/docs/VALIDATION.md) records real independent
  module builds, boot and rollback evidence plus reported benchmark scores.
- [N004 diagnostics](../nouveau/docs/N004-DIAGNOSTICS.md) records signed
  diagnostic module deployments.
- [Shared hardware diagnostics](HARDWARE-DIAGNOSTICS.md) documents the
  capture tool and its synthetic tests.
- [Hardware initialization investigation](HARDWARE-INITIALIZATION.md)
  records the platform evidence and firmware control experiment.

The [roadmap](TODO.md) tracks remaining qualification work. No experimental
driver has been qualified for unrestricted hardware use.
