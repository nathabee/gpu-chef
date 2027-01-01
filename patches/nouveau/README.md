# GPU-Chef Nouveau source deltas

This directory contains reviewed GPU-Chef changes to the Nouveau driver,
recorded as patches relative to the Linux kernel root. Record each
patch's source base, dependencies, application order and validation status.

External patches are retrieved from the commits pinned in
[upstream integration](../../nouveau/docs/N002-N003-BUILD.md). The
generated queues and aggregate upstream diffs remain in local workspaces;
they are not automatically accepted as GPU-Chef-authored changes.

## Export and integration

Use the [shared patch workflow](../../docs/PATCH-WORKFLOW.md) for export,
review and integration. Current Nouveau workspaces contain a Git repository
with kernel-root paths under `nouveau/work/<workspace>/src/`. Supply that
repository via `--repo`; do not use `--driver-tree` for these workspaces.

The baseline import and external patch commits are distinct from future
GPU-Chef commits. Export only reviewed project deltas, preserving their
dependency order. The exact build procedure is in the
[module build guide](../../nouveau/docs/BUILD.md) and acceptance criteria
in [validation](../../nouveau/docs/VALIDATION.md).

No GPU-Chef GF117 optimization patches have been accepted here yet.
