#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/reference.sh"
as_user
check_kernel
[[ $# == 0 ]] || die 'Usage: capture-build004.sh'
[[ "$(git -C "$KERNEL_ROOT" rev-parse HEAD)" == "$BUILD004_COMMIT" ]] || die 'Not the original Build004 commit.'
git -C "$KERNEL_ROOT" diff HEAD --quiet -- || die 'Tracked kernel changes detected; capture only the reference commit.'
B="$KERNEL_ROOT/debian/build/build-generic"
[[ -s "$B/.config" && -s "$B/Module.symvers" && -s "$B/include/generated/utsrelease.h" ]] || die 'Missing original Build004 artifacts.'
grep -qxF '#define UTS_RELEASE "7.0.0-999-generic"' "$B/include/generated/utsrelease.h" || die 'Wrong release in build tree.'
S="$PROJECT_ROOT/packages/build004-signed"
bash "$PROJECT_ROOT/scripts/deploy/verify-packages.sh" "$S"
D="$PROJECT_ROOT/docs/build004"
PATCH="$PROJECT_ROOT/patches/kernel/0001-experimental-abi-999.patch"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
git -C "$KERNEL_ROOT" format-patch -1 "$BUILD004_COMMIT" --stdout > "$T/patch"
[[ -s "$T/patch" ]] || die 'Empty reference patch.'
cp "$B/.config" "$T/kernel.config"
git -C "$KERNEL_ROOT" rev-parse HEAD^{tree} > "$T/source-tree.txt"
cp "$S/SHA256SUMS" "$T/package-SHA256SUMS.txt"
(
    cd "$B"
    sha256sum .config Module.symvers include/generated/utsrelease.h
) > "$T/build-artifact-SHA256SUMS.txt"
mkdir -p "$D" "$(dirname "$PATCH")"
copy_once() {
    if [[ -e "$2" ]]; then cmp -s "$1" "$2" || die "Different existing file: $2"; else cp -- "$1" "$2"; fi
}
copy_once "$T/patch" "$PATCH"
for f in kernel.config source-tree.txt package-SHA256SUMS.txt build-artifact-SHA256SUMS.txt; do
    copy_once "$T/$f" "$D/$f"
done
printf 'Reference exported: %s\nPatch: %s\n' "$D" "$PATCH"
echo 'Review the configuration and patch before committing. No signing keys copied.'
