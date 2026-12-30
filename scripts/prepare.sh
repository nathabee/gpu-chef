#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/reference.sh"
as_user
[[ $# -le 1 ]] || die 'Usage: prepare.sh [--check|--init|ABI]'
case "${1:---check}" in
--check)
    check_kernel
    printf 'Kernel source: %s\nVersion: %s\n' "$KERNEL_ROOT" "$(kernel_version)"
    git -C "$KERNEL_ROOT" log -1 --oneline
    B="$KERNEL_ROOT/debian/build/build-generic"
    for f in .config Module.symvers include/generated/utsrelease.h; do
        if [[ -s "$B/$f" ]]; then printf 'Found: %s\n' "$B/$f"; else printf 'Not present (normal before a new build): %s\n' "$B/$f"; fi
    done
    if [[ -f "$KERNEL_ROOT/debian/control" ]]; then
        (cd "$KERNEL_ROOT"; dpkg-checkbuilddeps)
    else echo 'Dependency check deferred until debian/control has been generated.'; fi
    ;;
--init)
    # No automatic fetch in an existing repository. Restore only from a pinned, shallow ref.
    PATCH="$PROJECT_ROOT/patches/kernel/0001-experimental-abi-999.patch"
    [[ -s "$PATCH" ]] || die 'Reference patch missing. Run capture-build004.sh on the original Build004 PC and commit its outputs first.'
    [[ "$KERNEL_ROOT" == "$PROJECT_ROOT/gpuchef-kernel-test-7.0.0-61" ]] || die '--init requires the standard kernel path.'
    [[ ! -e "$KERNEL_ROOT" ]] || die 'Kernel worktree already exists; use --check. Never overwrite it.'
    if [[ ! -e "$UPSTREAM_ROOT" ]]; then
        git clone --single-branch --no-tags --depth=1 --branch "$UPSTREAM_REF" "$UPSTREAM_URL" "$UPSTREAM_ROOT"
        [[ "$(git -C "$UPSTREAM_ROOT" rev-parse HEAD)" == "$BASE_COMMIT" ]] || die 'Remote ref differs from pinned base. No worktree created.'
    else
        git -C "$UPSTREAM_ROOT" cat-file -e "$BASE_COMMIT^{commit}" || die 'Pinned commit missing locally. Review remote/ref manually; do not fetch all history.'
    fi
    git -C "$UPSTREAM_ROOT" worktree add -b "$KERNEL_BRANCH" "$KERNEL_ROOT" "$BASE_COMMIT"
    git -C "$KERNEL_ROOT" am "$PATCH"
    if [[ -s "$PROJECT_ROOT/docs/build004/source-tree.txt" ]]; then
        [[ "$(git -C "$KERNEL_ROOT" rev-parse HEAD^{tree})" == "$(cat "$PROJECT_ROOT/docs/build004/source-tree.txt")" ]] || die 'Restored source tree does not match the recorded reference.'
    else die 'Missing source-tree fingerprint; review before building.'; fi
    echo 'Source prepared. Run prepare.sh 999 separately to generate packaging metadata.'
    ;;
*)
    ABI="$1"
    [[ "$ABI" =~ ^[0-9]+$ ]] || die 'Usage: prepare.sh [--check|--init|ABI]'
    check_kernel
    cd "$KERNEL_ROOT"
    [[ ! -d debian/build && ! -d debian/stamps ]] || die 'Existing build artifacts detected. Use --check; never clean Build004 automatically.'
    CHANGELOG=debian.hwe-7.0/changelog
    sed -E -i "1s/(\\([0-9]+\\.[0-9]+\\.[0-9]+-)[0-9]+(\\.)/\\1${ABI}\\2/" "$CHANGELOG"
    head -n 1 "$CHANGELOG"
    mkdir -p "$PROJECT_ROOT/logs"
    LOG="$(mktemp "$PROJECT_ROOT/logs/prepare-$(date +%Y%m%d-%H%M%S)-XXXXXX.log")"
    fakeroot debian/rules clean "${package_flags[@]}" 2>&1 | tee "$LOG"
    dpkg-checkbuilddeps
    echo "Packaging prepared. Log: $LOG"
    echo 'Review git diff; record intentional ABI/patch changes before building.'
    ;;
esac
