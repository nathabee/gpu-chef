#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../scripts/lib/reference.sh"
check_kernel
B="$KERNEL_ROOT/debian/build/build-generic"
for f in .config Module.symvers include/generated/utsrelease.h; do
    [[ -s "$B/$f" ]] || die "Missing $B/$f"
done
cat "$B/include/generated/utsrelease.h"
grep -E '^CONFIG_(DRM_NOUVEAU|MODVERSIONS|MODULE_SIG|MODULE_SIG_ALL|MODULE_SIG_FORCE)=' "$B/.config" || true
(cd "$B"; sha256sum .config Module.symvers include/generated/utsrelease.h)
echo 'Check generated paths after parent rename:'
ls -ld "$B/Makefile" "$B/source" 2>/dev/null || true
if [[ -L "$B/source" && ! -e "$B/source" ]]; then die 'Broken build source link; investigate before building.'; fi
if grep -F "$HOME/coding/github/gpuchef/" "$B/Makefile" 2>/dev/null; then die 'Old absolute source path found; investigate before building.'; fi
echo 'Readiness only. Standalone stock module build, symbol compatibility, and signing require separate validation.'
