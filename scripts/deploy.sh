#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/reference.sh"
as_user
MODE="${1:---check}"
BUILD="${2:-build004}"
[[ "$MODE" == --check || "$MODE" == --create ]] || die 'Usage: deploy.sh {--check|--create} build004'
[[ $# -le 2 ]] || die 'Too many arguments.'
build_id "$BUILD"
SRC="$PROJECT_ROOT/packages/$BUILD-signed"
DEST="$PROJECT_ROOT/deploy/gpu-chef"
bash "$PROJECT_ROOT/scripts/deploy/verify-packages.sh" "$SRC"
shopt -s nullglob
IMAGES=("$SRC"/linux-image-unsigned-*-generic_*.deb)
[[ ${#IMAGES[@]} == 1 ]] || die 'Exactly one signed kernel image required.'
PKG="$(dpkg-deb -f "${IMAGES[0]}" Package)"
REL="${PKG#linux-image-unsigned-}"
MODS=("$SRC"/linux-modules-"$REL"_*.deb)
[[ ${#MODS[@]} == 1 && -f "$SRC/gpuchef-boot.cert.der" ]] || die 'Missing modules or public certificate.'
[[ "$(dpkg-deb -f "${IMAGES[0]}" Version)" == "$(dpkg-deb -f "${MODS[0]}" Version)" ]] || die 'Package version mismatch.'
echo "Source: $SRC"
echo "Destination: $DEST"
echo "Kernel release: $REL"
HARDWARE_TOOL="$PROJECT_ROOT/scripts/tools/hardware-diagnostics.py"
[[ -f "$HARDWARE_TOOL" && ! -L "$HARDWARE_TOOL" ]] || die 'Missing or unsafe hardware diagnostic tool.'
[[ "$MODE" == --create ]] || { echo 'Checks complete; no files copied.'; exit 0; }
mkdir -p "$PROJECT_ROOT/deploy"
T="$(mktemp -d "$PROJECT_ROOT/deploy/.stage-XXXXXX")"
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/gpu-chef"/{packages,scripts,docs,logs,benchmarks/hdd,benchmarks/ssd}
cp -p "$SRC"/*.deb "$SRC"/*.der "$SRC/SHA256SUMS" "$T/gpu-chef/packages/"
# Only top-level reviewed Markdown docs and laptop scripts; never keys, raw logs or source trees.
for f in "$PROJECT_ROOT/scripts/deploy/"*.sh; do
    [[ -f "$f" && ! -L "$f" ]] || die "Unsafe script: $f"
    install -m 755 "$f" "$T/gpu-chef/scripts/"
done
mkdir -p "$T/gpu-chef/scripts/tools"
install -m 755 "$HARDWARE_TOOL" "$T/gpu-chef/scripts/tools/"
for f in "$PROJECT_ROOT/docs/"*.md; do
    [[ -f "$f" && ! -L "$f" ]] || die "Unsafe document: $f"
    cp -p "$f" "$T/gpu-chef/docs/"
done
cp "$PROJECT_ROOT/docs/LAPTOP.md" "$T/gpu-chef/README.md"
printf '%s\n' "$BUILD" > "$T/gpu-chef/BUILD-ID"
bash "$T/gpu-chef/scripts/verify-packages.sh"
if [[ -e "$DEST" || -L "$DEST" ]]; then
    [[ -d "$DEST" && ! -L "$DEST" ]] || die 'Existing deployment path is not a normal directory.'
    mkdir -p "$PROJECT_ROOT/deploy/archive"
    BACKUP="$(mktemp -d "$PROJECT_ROOT/deploy/archive/gpuchef-$(date +%Y%m%d-%H%M%S)-XXXXXX")"
    mv -T "$DEST" "$BACKUP/gpu-chef"
    echo "Previous deployment preserved at $BACKUP/gpu-chef"
fi
mv -T "$T/gpu-chef" "$DEST"
echo "USB-ready folder: $DEST (copy the whole gpu-chef directory manually)"
