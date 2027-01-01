#!/usr/bin/env bash
# Compile only external Nouveau modules against the staged Build004 headers.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/variant-common.sh"
[[ $# == 1 ]] || die 'Usage: build.sh {stock|nouveau-fix|nouveau-dkms|nouveau-dkms-fermi|nouveau-dkms-fermi-core|gpuchef-diagnostics} (JOBS=4 by default)'
choose_variant "$1"
as_user
[[ -f "$WORK/PREPARED" ]] || die "Run prepare.sh $VARIANT first and resolve all conflicts."
[[ ! -e "$WORK/BUILD-OK" ]] || die 'Build already validated. Keep it as a reference; move workspace aside for a fresh build.'
check_reference
check_headers
if [[ "$VARIANT" == gpuchef-diagnostics ]]; then
    p=0001-gf117-thermal-diagnostics.patch
    cmp "$PROJECT_ROOT/patches/nouveau/$p" "$WORK/queue/$p"
    (cd "$WORK/queue"; sha256sum --strict -c "$WORK/patch-sha256")
fi
for cmd in make modinfo modprobe readelf python3; do command -v "$cmd" >/dev/null || die "Missing $cmd"; done
[[ "$(cat "$WORK/kernel-commit")" == "$BUILD004_COMMIT" && "$(cat "$WORK/variant")" == "$VARIANT" && "$(cat "$WORK/upstream-commit")" == "$PIN" ]] || die 'Workspace provenance mismatch.'
[[ "$(local_git rev-parse HEAD)" == "$(cat "$WORK/prepared-commit")" ]] || die 'Prepared commit changed.'
local_git diff --quiet && local_git diff --cached --quiet || die 'Source changes after prepare (make a separately reviewed variant).'
JOBS="${JOBS:-4}"
[[ "$JOBS" =~ ^[1-9][0-9]?$ ]] || die 'JOBS must be between 1 and 99.'
D="$SRC/$DRIVER"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$WORK/build-$STAMP.log"
exec > >(tee "$LOG") 2>&1
trap 'rc=$?; if ((rc)); then echo "Build/check FAILED (exit $rc); log: $LOG" >&2; fi' EXIT
echo "=== $ID module-only build ==="
echo "Kernel: $REFERENCE_RELEASE"
echo "Source: $(local_git rev-parse HEAD)"
echo "Compiler: $(gcc-13 --version | head -n 1)"
echo "Jobs: $JOBS"
# Clear settings that could redirect builds, bypass modpost, sign or change ABI.
# The LAB_REPO_REV compile flag is used by the xnderv tester build.
extra=()
if [[ "$VARIANT" == nouveau-fix ]]; then
    extra+=("KCFLAGS=-DLAB_REPO_REV=\\\"gpu-chef-${PIN:0:12}\\\"")
fi
time env -u MAKEFLAGS -u MFLAGS -u KBUILD_OUTPUT -u KBUILD_SRC -u KBUILD_EXTMOD \
    -u KBUILD_MODPOST_WARN -u KBUILD_MODPOST_NOFINAL -u KBUILD_EXTRA_SYMBOLS \
    -u KBUILD_SIGN_PIN -u KCONFIG_CONFIG -u KCFLAGS -u KCPPFLAGS -u CFLAGS_MODULE \
    -u LLVM -u ARCH -u CROSS_COMPILE \
    make -C "$HDR" M="$D" CC=gcc-13 -j"$JOBS" "${extra[@]}" modules
M="$D/nouveau.ko"
[[ -s "$M" ]] || die 'Missing nouveau.ko'
[[ "$(modinfo -F name "$M")" == nouveau ]] || die 'Module name mismatch.'
[[ "$(modinfo -F vermagic "$M")" == "$(modinfo -F vermagic "$OLD")" ]] || die 'Vermagic mismatch.'
[[ -z "$(modinfo -F signer "$M")" ]] || die 'Unexpected signature. This stage must be unsigned.'
modprobe --show-modversions "$OLD" | LC_ALL=C sort > "$WORK/original.modversions"
modprobe --show-modversions "$M" | LC_ALL=C sort > "$WORK/variant.modversions"
python3 - "$REF/Module.symvers" "$WORK/original.modversions" "$WORK/variant.modversions" <<'PY'
import sys
from pathlib import Path
symbols = {}
for line in Path(sys.argv[1]).read_text().splitlines():
    crc, sym, *_ = line.split()
    symbols[sym] = int(crc, 16)
def imports(path):
    d = {}
    for line in Path(path).read_text().splitlines():
        crc, sym = line.split()
        if sym in d:
            sys.exit("Duplicate import: " + sym)
        d[sym] = int(crc, 16)
    if not d:
        sys.exit("No modversions in " + path)
    return d
old, new = map(imports, sys.argv[2:])
if len(old) != 670:
    sys.exit("Unexpected original import count")
bad = [(sym, hex(crc), symbols.get(sym)) for sym, crc in new.items() if symbols.get(sym) != crc]
if bad:
    for row in bad:
        print("CRC mismatch or unknown symbol:", *row)
    sys.exit(1)
print(f"Verified {len(new)} imported symbol CRCs against Build004 Module.symvers.")
print("New imports:", ", ".join(sorted(new.keys() - old.keys())) or "none")
print("Removed imports:", ", ".join(sorted(old.keys() - new.keys())) or "none")
PY
readelf -SW "$M" > "$WORK/elf-sections.txt"
for section in '__versions' '\.BTF' '\.BTF\.base'; do
    grep -Eq " ${section} " "$WORK/elf-sections.txt" || die "Missing ELF section $section"
done
for field in alias depends; do
    if [[ "$field" == depends ]]; then
        modinfo -F "$field" "$OLD" | tr ',' '\n' | LC_ALL=C sort > "$WORK/original.$field"
        modinfo -F "$field" "$M" | tr ',' '\n' | LC_ALL=C sort > "$WORK/variant.$field"
    else
        modinfo -F "$field" "$OLD" | LC_ALL=C sort > "$WORK/original.$field"
        modinfo -F "$field" "$M" | LC_ALL=C sort > "$WORK/variant.$field"
    fi
    if ! diff -u "$WORK/original.$field" "$WORK/variant.$field" > "$WORK/$field.diff"; then
        echo "REVIEW: $field changed; see $WORK/$field.diff"
    else
        echo "$field unchanged."
    fi
done
if [[ "$VARIANT" == stock ]]; then
    cmp "$WORK/original.modversions" "$WORK/variant.modversions"
fi
if [[ "$VARIANT" == stock || "$VARIANT" == gpuchef-diagnostics ]]; then
    cmp "$WORK/original.alias" "$WORK/variant.alias"
    cmp "$WORK/original.depends" "$WORK/variant.depends"
fi
modinfo "$M" > "$WORK/modinfo.txt"
modinfo -p "$M" > "$WORK/module-parameters.txt"
local_git diff --quiet && local_git diff --cached --quiet || die 'Tracked sources changed during build.'
check_headers
# Record local artifacts, but do not copy, sign or install them.
(cd "$D"; sha256sum -- *.ko) > "$WORK/module-sha256"
find "$D" -maxdepth 2 -name '*.ko' -type f -exec ls -lh {} \;
touch "$WORK/BUILD-OK"
echo "Build/ABI checks complete: $M"
echo "Experimental drivers are NOT approved for hardware use."
echo "No signing, installation, initramfs update or reboot performed."
