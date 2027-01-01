#!/usr/bin/env bash
# Shared build-only helpers for the isolated Nouveau variants.
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib/reference.sh"
source "$PROJECT_ROOT/nouveau/config/variants.conf"
DRIVER=drivers/gpu/drm/nouveau
REF="$KERNEL_ROOT/debian/build/build-generic"
PKG="$PROJECT_ROOT/packages/build004-signed"
OLD="$REF/$DRIVER/nouveau.ko"

choose_variant() {
    VARIANT="$1"
    case "$VARIANT" in
        stock) ID=N001-stock-rebuild; URL=; PIN= ;;
        nouveau-fix) ID=N002-nouveau-fix; URL="$FIX_URL"; PIN="$FIX_COMMIT" ;;
        nouveau-dkms) ID=N003-nouveau-dkms; URL="$DKMS_URL"; PIN="$DKMS_COMMIT" ;;
        nouveau-dkms-fermi) ID=N003-fermi; URL="$DKMS_URL"; PIN="$DKMS_COMMIT" ;;
        nouveau-dkms-fermi-core) ID=N003-fermi-core; URL="$DKMS_URL"; PIN="$DKMS_COMMIT" ;;
        gpuchef-diagnostics) ID=N004-gpuchef-diagnostics; URL=; PIN= ;;
        *) die 'Variant must be stock, nouveau-fix, nouveau-dkms, nouveau-dkms-fermi, nouveau-dkms-fermi-core or gpuchef-diagnostics.' ;;
    esac
    WORK="$PROJECT_ROOT/nouveau/work/$ID"
    SRC="$WORK/src"
    HDR="$WORK/headers/usr/src/linux-headers-$REFERENCE_RELEASE"
    UP="$PROJECT_ROOT/nouveau/upstream/$VARIANT"
    [[ "$VARIANT" != nouveau-dkms-fermi && "$VARIANT" != nouveau-dkms-fermi-core ]] || UP="$PROJECT_ROOT/nouveau/upstream/nouveau-dkms"
}
check_reference() {
    as_user
    check_kernel
    git -C "$KERNEL_ROOT" cat-file -e "$BUILD004_COMMIT^{commit}" || die 'Missing Build004 commit.'
    git -C "$KERNEL_ROOT" cat-file -e "$BUILD004_COMMIT:$DRIVER/Kbuild" || die 'Missing reference Nouveau Kbuild.'
    [[ -s "$OLD" && -s "$REF/vmlinux" ]] || die 'Missing Build004 module or vmlinux.'
    (cd "$REF"; sha256sum --strict -c <<'HASHES'
d960fc2c2c27eed6681094e65bc058d461c20abcae0e33a64f4370d4cac66561  .config
3558c2fc3a439b3f8806533559bb9d5bfb12efb7751f62ed32e2d44999cd941c  Module.symvers
4773dc9a09e644f692d9f23da415c2c9273743cec7d9ad8a9e49dd9cc4c55b61  include/generated/utsrelease.h
HASHES
    )
    [[ "$(gcc-13 -dumpfullversion)" == 13.3.0 ]] || die 'Expected GCC 13.3.0.'
}
check_headers() {
    cmp "$REF/.config" "$HDR/.config"
    cmp "$REF/Module.symvers" "$HDR/Module.symvers"
    [[ "$(awk '$2 == "UTS_RELEASE" {print $3}' "$HDR/include/generated/utsrelease.h")" == "\"$REFERENCE_RELEASE\"" ]] || die 'Header release mismatch.'
    [[ -s "$HDR/vmlinux" ]] || die 'Missing local BTF vmlinux.'
    cmp "$HDR/vmlinux" "$REF/vmlinux"
    [[ -f "$HDR/Makefile" && -x "$HDR/scripts/mod/modpost" ]] || die 'Headers lack Kbuild Makefile or modpost.'
}
local_git() {
    git -C "$SRC" -c core.hooksPath=/dev/null -c core.autocrlf=false "$@"
}
commit_source() {
    local_git -c user.name='GPU-Chef build' -c user.email='build@localhost' -c commit.gpgsign=false commit -qm "$1"
}
# Use only files from the exact pinned Git object, not a dirty checkout.
get_patch() {
    local path="$1"
    [[ "$path" =~ ^[a-zA-Z0-9._/-]+$ && "$path" != /* && "$path" != *..* ]] || die "Unsafe patch path: $path"
    git -C "$UP" show "$PIN:$path" > "$WORK/queue/$2"
}
# Validate the actual paths git apply will use. Reject empty, rename or out-of-driver patches.
patch_paths() {
    local patch="$1"; shift
    local_git apply --numstat -z "$@" "$patch" > "$WORK/paths.tmp" || return 1
    python3 - "$WORK/paths.tmp" "$DRIVER/" <<'PY'
import pathlib, sys
records = pathlib.Path(sys.argv[1]).read_bytes().split(b'\0')
prefix = sys.argv[2].encode()
paths = []
for r in records:
    if not r:
        continue
    parts = r.split(b'\t', 2)
    if len(parts) != 3:
        sys.exit("Unexpected patch path record")
    path = parts[2]
    if not path.startswith(prefix) or any(p in (b'', b'..', b'.', b'.git') for p in path.split(b'/')):
        sys.exit("Patch outside Nouveau or unsupported rename: " + repr(path))
    paths.append(path)
if not paths:
    sys.exit("Empty patch")
PY
}
# Apply one patch atomically; reverse check is only used for permitted backports.
apply_one() {
    local patch="$1" kind="$2" allow_reverse="$3" label="$4"
    local args=(-p1)
    [[ "$kind" == driver ]] && args+=(--directory="$DRIVER")
    echo "=== Patch: $label ==="
    patch_paths "$patch" "${args[@]}" || die "Invalid patch paths: $label"
    if local_git apply --index --check --whitespace=nowarn "${args[@]}" "$patch"; then
        local_git apply --index --whitespace=nowarn "${args[@]}" "$patch"
        local_git diff --cached --quiet && die "Patch has no effect: $label"
        commit_source "Apply $label"
        printf 'applied\t%s\n' "$label" | tee -a "$WORK/series.tsv"
    elif [[ "$allow_reverse" == yes ]] && local_git apply --index --check --reverse --whitespace=nowarn "${args[@]}" "$patch"; then
        printf 'already-present (reverse check)\t%s\n' "$label" | tee -a "$WORK/series.tsv"
    else
        die "Patch conflict: $label (not skipped or forced). See $WORK/prepare.log."
    fi
}
