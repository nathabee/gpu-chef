#!/usr/bin/env bash
# Fetch and apply the pinned variants to a fresh Build004 driver-only Git tree.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/variant-common.sh"
[[ $# == 1 || ( $# == 2 && "${1:-}" == nouveau-fix && "${2:-}" == --resume ) ]] ||
    die 'Usage: prepare.sh {stock|nouveau-fix|nouveau-dkms|nouveau-dkms-fermi|nouveau-dkms-fermi-core|gpuchef-diagnostics} (nouveau-fix [--resume])'
RESUME=0
[[ $# == 1 ]] || RESUME=1
choose_variant "$1"
check_reference
for cmd in dpkg-deb git python3 modinfo; do command -v "$cmd" >/dev/null || die "Missing $cmd"; done
if (( RESUME )); then
    [[ -d "$WORK" && -d "$SRC/.git" && -d "$WORK/queue" && ! -e "$WORK/PREPARED" ]] ||
        die 'Resume requires the incomplete N002 workspace.'
    [[ "$(cat "$WORK/variant")" == "$VARIANT" && "$(cat "$WORK/kernel-commit")" == "$BUILD004_COMMIT" &&
       "$(cat "$WORK/upstream-commit")" == "$PIN" ]] || die 'Workspace provenance mismatch.'
    [[ "$(git -C "$UP" rev-parse "$PIN^{commit}")" == "$PIN" ]] || die 'Pinned upstream unavailable.'
    check_headers
    [[ -z "$(local_git status --porcelain --untracked-files=all)" ]] || die 'Resume requires a clean source tree.'
    [[ "$(local_git rev-list --count HEAD)" == 6 ]] || die 'Resume expects only the base and five successful fixes.'
    [[ "$(local_git rev-list --max-parents=0 HEAD)" == "$(cat "$WORK/local-base-commit")" ]] || die 'Local base mismatch.'
    [[ "$(local_git rev-parse "$(cat "$WORK/local-base-commit"):$DRIVER")" == \
       "$(git -C "$KERNEL_ROOT" rev-parse "$BUILD004_COMMIT:$DRIVER")" ]] || die 'Driver baseline mismatch.'
    exec > >(tee -a "$WORK/prepare.log") 2>&1
    trap 'rc=$?; if ((rc)); then echo "Resume FAILED (exit $rc); workspace retained: $WORK" >&2; fi' EXIT
    echo "=== Resume $ID / Build004 ($REFERENCE_RELEASE) ==="
else
    [[ ! -e "$WORK" && ! -L "$WORK" ]] || die "Workspace exists: $WORK. Move it aside explicitly to retry."
    mkdir -p "$PROJECT_ROOT/nouveau/work" "$PROJECT_ROOT/nouveau/upstream"
    mkdir "$WORK"
    exec > >(tee "$WORK/prepare.log") 2>&1
    trap 'rc=$?; if ((rc)); then echo "Preparation FAILED (exit $rc); workspace retained: $WORK" >&2; fi' EXIT
    mkdir -p "$SRC" "$WORK/headers" "$WORK/queue"
    echo "=== $ID / Build004 ($REFERENCE_RELEASE) ==="
    printf '%s\n' "$BUILD004_COMMIT" > "$WORK/kernel-commit"
    printf '%s\n' "$VARIANT" > "$WORK/variant"
    printf '%s\n' "$PIN" > "$WORK/upstream-commit"
    printf 'status\tupstream path\n' > "$WORK/series.tsv"
    echo '=== Verify reference packages ==='
    (cd "$PKG"; sha256sum --strict -c SHA256SUMS)
    # Extract into this variant only; no /usr/src install and no shared header modifications.
    for pkg in "linux-hwe-7.0-headers-7.0.0-999_${REFERENCE_VERSION}_all.deb" \
               "linux-headers-${REFERENCE_RELEASE}_${REFERENCE_VERSION}_amd64.deb" \
               "linux-lib-rust-${REFERENCE_RELEASE}_${REFERENCE_VERSION}_amd64.deb"; do
        [[ -f "$PKG/$pkg" ]] || die "Missing $pkg"
        dpkg-deb -x "$PKG/$pkg" "$WORK/headers"
    done
    [[ ! -L "$HDR/vmlinux" ]] || die 'Unexpected vmlinux symlink.'
    cp --reflink=auto "$REF/vmlinux" "$HDR/vmlinux"
    check_headers
    echo '=== Extract only Nouveau from the pinned kernel commit ==='
    git -C "$KERNEL_ROOT" archive "$BUILD004_COMMIT" "$DRIVER" | tar -xf - -C "$SRC"
    git init -q "$SRC"
    local_git add -f -- "$DRIVER"
    commit_source "Build004 Nouveau $BUILD004_COMMIT"
    local_git rev-parse HEAD > "$WORK/local-base-commit"
    if [[ -n "$PIN" ]]; then
        echo "=== Fetch pinned $VARIANT: $PIN ==="
        if [[ ! -e "$UP" ]]; then
            mkdir "$UP"
            git init -q "$UP"
            git -C "$UP" remote add origin "$URL"
        fi
        [[ -d "$UP/.git" ]] || die "Not an isolated Git clone: $UP"
        [[ "$(git -C "$UP" remote get-url origin)" == "$URL" || "$(git -C "$UP" remote get-url origin)" == "${URL%.git}" ]] || die "Unexpected upstream origin: $UP"
        if ! git -C "$UP" cat-file -e "$PIN^{commit}" 2>/dev/null; then
            git -C "$UP" fetch --no-tags --depth=1 origin "$PIN"
        fi
        [[ "$(git -C "$UP" rev-parse "$PIN^{commit}")" == "$PIN" ]] || die 'Pinned upstream commit not found.'
        # No external checkout, scripts, DKMS installation or arbitrary build commands.
    fi
fi # fresh workspace
case "$VARIANT" in
    gpuchef-diagnostics)
        # Our own minimal patch; no external source fetch or reclocking code.
        p=0001-gf117-thermal-diagnostics.patch
        cp -- "$PROJECT_ROOT/patches/nouveau/$p" "$WORK/queue/$p"
        apply_one "$WORK/queue/$p" kernel no "GPU-Chef $p"
        ;;
    nouveau-fix)
        fixes=(
            docs/upstream/v2-0001-drm-nouveau-idle-channel-before-engobj-dtor.patch
            docs/upstream/v3-0001-drm-nouveau-therm-nv50-mask-pwm-update-bit.patch
            docs/upstream/v3-0002-drm-nouveau-therm-gf119-mask-pwm-update-bit.patch
            docs/upstream/v1-0001-drm-nouveau-pmu-propagate-memx-send-errors.patch
            docs/upstream/v1-0002-drm-nouveau-fb-propagate-gf100-ram-exec-errors.patch
        )
        if (( RESUME )); then
            # Verify the exact successful prefix and patch bytes, not just HEAD.
            expected="$(printf 'status\tupstream path\n'; printf 'applied\t%s\n' "${fixes[@]}")"
            [[ "$(cat "$WORK/series.tsv")" == "$expected" ]] || die 'Unexpected patch history; stop for review.'
            expected="$(printf 'Build004 Nouveau %s\n' "$BUILD004_COMMIT"; printf 'Apply %s\n' "${fixes[@]}")"
            [[ "$(local_git log --reverse --format=%s)" == "$expected" ]] || die 'Unexpected commit history.'
            for p in "${fixes[@]}"; do
                git -C "$UP" show "$PIN:$p" | cmp - "$WORK/queue/${p##*/}"
            done
        else
            for p in "${fixes[@]}"; do
                f="$WORK/queue/${p##*/}"; get_patch "$p" "${p##*/}"
                apply_one "$f" kernel yes "$p"
            done
        fi
        # The unversioned clock patch is the first choice of the upstream
        # tester series; the -v7.2/-v7.3 alternatives are not our Linux 7.0.
        for p in lab/0002-LAB-fermi-reclock-instrumented.patch \
                 patches/0004-LAB-pmu-perf-load.patch \
                 lab/0007-LAB-fermi-memory-reclock.patch; do
            f="$WORK/queue/${p##*/}"
            if [[ -e "$f" ]]; then
                git -C "$UP" show "$PIN:$p" | cmp - "$f"
            else
                get_patch "$p" "${p##*/}"
            fi
            if [[ "$p" == lab/0002-LAB-fermi-reclock-instrumented.patch ]] &&
               ! local_git apply --index --check --whitespace=nowarn -p1 --directory="$DRIVER" "$f"; then
                # Preserve the downloaded original, adapt only the known old-side
                # Build004 error-handling context, check the entire result strictly.
                ported="$WORK/queue/0002-LAB-fermi-reclock-instrumented-build004-v2.patch"
                if [[ -e "$ported" ]]; then
                    tmp="$(mktemp -d "$WORK/.port-check-XXXXXX")"
                    python3 "$PROJECT_ROOT/nouveau/scripts/lib/port-n002-clock.py" "$f" "$tmp/ported.patch" "$SRC"
                    cmp "$tmp/ported.patch" "$ported"
                    rm -r -- "$tmp"
                else
                    python3 "$PROJECT_ROOT/nouveau/scripts/lib/port-n002-clock.py" "$f" "$ported" "$SRC"
                fi
                apply_one "$ported" driver no "$p [Build004 context port v2; P-state fix already present]"
            else
                apply_one "$f" driver no "$p"
            fi
        done
        ;;
    nouveau-dkms|nouveau-dkms-fermi|nouveau-dkms-fermi-core)
        # Native v7.0 port: follow full upstream series and its v7.0 matrix
        # exclusions. No DKMS compatibility tarball, no installer.
        git -C "$UP" show "$PIN:patches/series" > "$WORK/upstream-series"
        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line%%#*}"
            line="$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
            [[ -n "$line" ]] || continue
            [[ "$line" =~ ^[0-9]{4}-[a-zA-Z0-9._-]+\.patch$ ]] || die "Unexpected series entry: $line"
            p="patches/$line"
            if [[ "$VARIANT" == nouveau-dkms-fermi-core ]]; then
                # Deliberately reduced native Fermi comparison build:
                # the successful 0001..0019 group and 0039 clock telemetry.
                n=$((10#${line:0:4}))
                if ! (( (n >= 1 && n <= 19) || n == 39 )); then
                    printf 'excluded: outside GPU-Chef Fermi-Core comparison profile\t%s\n' "$p" >> "$WORK/series.tsv"
                    continue
                fi
            elif [[ "$VARIANT" == nouveau-dkms-fermi ]]; then
                # Pinned upstream matrix-builder's fermi + universal + universal_ext
                # classification, with native v7.0 exclusions handled below.
                n=$((10#${line:0:4}))
                if ! (( (n >= 1 && n <= 19) || (n >= 39 && n <= 44) || (n >= 51 && n <= 57) )); then
                    printf 'excluded: outside upstream Fermi profile\t%s\n' "$p" >> "$WORK/series.tsv"
                    continue
                fi
            fi
            get_patch "$p" "$line"
            case "$line" in
                0004-*) printf 'excluded: DKMS tarball shims\t%s\n' "$p" >> "$WORK/series.tsv"; continue ;;
                0034-*|0035-*) printf 'excluded: native v7.0 matrix backport\t%s\n' "$p" >> "$WORK/series.tsv"; continue ;;
                0042-*) printf 'excluded: native v7.0 kzalloc_obj API\t%s\n' "$p" >> "$WORK/series.tsv"; continue ;;
            esac
            apply_one "$WORK/queue/$line" driver yes "$p"
        done < "$WORK/upstream-series"
        ;;
esac
local_git rev-parse HEAD > "$WORK/prepared-commit"
local_git diff --binary "$(cat "$WORK/local-base-commit")" HEAD -- "$DRIVER" > "$WORK/upstream-delta.patch"
local_git diff --stat "$(cat "$WORK/local-base-commit")" HEAD
if [[ "$VARIANT" != stock ]]; then
    [[ -s "$WORK/upstream-delta.patch" ]] || die 'No variant changes.'
    (cd "$WORK/queue"; sha256sum -- *.patch) > "$WORK/patch-sha256"
fi
touch "$WORK/PREPARED"
echo "Prepared: $WORK"
echo "Review: $WORK/series.tsv and upstream-delta.patch"
echo "No compilation, signing or installation performed."
