#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/reference.sh"
as_user
check_kernel
if [[ "${1:---check}" == --check ]]; then
    bash "$PROJECT_ROOT/scripts/prepare.sh" --check
    echo "Planned build: fakeroot debian/rules binary ${package_flags[*]}"
    echo 'No compilation was started.'
    exit 0
fi
[[ "$1" == --build && $# -ge 2 && $# -le 3 ]] || die 'Usage: build.sh --check | --build build005 [--resume]'
BUILD="$2"; build_id "$BUILD"
[[ "$BUILD" != build004 ]] || die 'Build004 is reserved and must remain intact.'
[[ "${3:-}" == '' || "${3:-}" == --resume ]] || die 'Unknown option.'
OUT="$PROJECT_ROOT/packages/$BUILD"
[[ ! -e "$OUT" && ! -e "$OUT-signed" ]] || die 'Build output already exists. Choose a new build ID.'
if [[ -d "$KERNEL_ROOT/debian/build" || -d "$KERNEL_ROOT/debian/stamps" ]]; then
    [[ "${3:-}" == --resume ]] || die 'Existing build files. Use --resume only for an intentional incremental build; it may modify these artifacts.'
fi
[[ -f "$KERNEL_ROOT/debian/control" ]] || die 'Prepare packaging first.'
JOBS="${JOBS:-$(nproc)}"
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die 'Invalid JOBS.'
VERSION="$(kernel_version)"
mkdir -p "$PROJECT_ROOT/logs" "$PROJECT_ROOT/packages"
LOG="$(mktemp "$PROJECT_ROOT/logs/$BUILD-$(date +%Y%m%d-%H%M%S)-XXXXXX.log")"
T="$(mktemp -d "$PROJECT_ROOT/packages/.collect-XXXXXX")"
trap 'rm -rf -- "$T"' EXIT
touch "$T/start"
{
    printf 'Version: %s\nSource: %s\nCommit: %s\nCompiler: ' "$VERSION" "$KERNEL_ROOT" "$(git -C "$KERNEL_ROOT" rev-parse HEAD)"
    gcc --version | sed -n '1p'
    cd "$KERNEL_ROOT"
    dpkg-checkbuilddeps
    time DEB_BUILD_OPTIONS="parallel=$JOBS" fakeroot debian/rules binary "${package_flags[@]}"
} 2>&1 | tee "$LOG"
mkdir "$T/out"
PARENT="$(dirname "$KERNEL_ROOT")"
shopt -s nullglob
for f in "$PARENT"/*.deb; do
    [[ "$f" -nt "$T/start" ]] || continue
    [[ "$(dpkg-deb -f "$f" Version)" == "$VERSION" ]] || continue
    cp -p "$f" "$T/out/"
done
IMAGES=("$T/out"/linux-image-unsigned-*-generic_*.deb)
[[ ${#IMAGES[@]} == 1 ]] || die "Expected one new image package; inspect output in $PARENT and $LOG."
KVER="$(dpkg-deb -f "${IMAGES[0]}" Package)"
KVER="${KVER#linux-image-unsigned-}"
MODULES=("$T/out"/linux-modules-"$KVER"_*.deb)
[[ ${#MODULES[@]} == 1 ]] || die 'Matching modules package missing.'
printf 'Modules dependencies: %s\n' "$(dpkg-deb -f "${MODULES[0]}" Depends)" | tee -a "$LOG"
mv -T "$T/out" "$OUT"
echo "Packages: $OUT. Inspect dependency metadata, then sign. Log: $LOG"
