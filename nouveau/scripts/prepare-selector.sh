#!/usr/bin/env bash
# Package the four existing, build/ABI-validated module builds. Never rebuild a module.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/variant-common.sh"
as_user
MODE="${1:-}"
[[ $# -ge 1 && $# -le 2 && ( "$MODE" == --check || "$MODE" == --create ) ]] ||
    die 'Usage: prepare-selector.sh {--check|--create} [nouveau/work/N001-stock-XXXXXX]'
STOCK="$(realpath -e -- "${2:-$PROJECT_ROOT/nouveau/work/N001-stock-WzFJwe}")"
case "$STOCK" in "$PROJECT_ROOT"/nouveau/work/N001-stock-*) ;; *) die 'Expected isolated stock workspace.';; esac
[[ -d "$STOCK" && "$(dirname "$STOCK")" == "$PROJECT_ROOT/nouveau/work" ]] || die 'Invalid stock workspace.'
HERE="$PROJECT_ROOT/nouveau/scripts/deploy"
COMMON="$PROJECT_ROOT/deploy/gpu-chef"
DEST="$COMMON/nouveau/selector"
KEY="$PROJECT_ROOT/keys/gpuchef-boot.key.pem"
PEM="$PROJECT_ROOT/keys/gpuchef-boot.cert.pem"
DER="$PROJECT_ROOT/keys/gpuchef-boot.cert.der"
CERT_FP='72FAD92AD9133099C6597411441D0F3DD4511ABA398EE2DE7D8359B95B5E21CE'
variants=(stock nouveau-fix nouveau-dkms-fermi-core gpuchef-diagnostics)
declare -A count=([stock]=670 [nouveau-fix]=679 [nouveau-dkms-fermi-core]=682 [gpuchef-diagnostics]=670)
declare -A work module source_commit upstream sourceversion raw_hash
check_reference
[[ "$(git -C "$KERNEL_ROOT" rev-parse HEAD)" == "$BUILD004_COMMIT" ]] || die 'Kernel source not at Build004 reference.'
[[ -d "$COMMON" && ! -L "$COMMON" && ! -L "$COMMON/nouveau" ]] || die 'Create and verify the common Build004 deployment first.'
[[ "$(cat "$COMMON/BUILD-ID")" == build004 ]] || die 'Common deployment is not Build004.'
for f in "$KEY" "$PEM" "$DER" "$PKG/gpuchef-boot.cert.der"; do
    [[ -s "$f" && ! -L "$f" ]] || die "Missing signing input: $f"
done
test -x "$REF/scripts/sign-file" || die 'Missing scripts/sign-file.'
bash "$PROJECT_ROOT/scripts/deploy/verify-packages.sh" "$PKG"
cmp "$PKG/SHA256SUMS" "$COMMON/packages/SHA256SUMS"
(cd "$COMMON/packages"; sha256sum --strict -c SHA256SUMS)
cmp "$DER" "$PKG/gpuchef-boot.cert.der"
openssl x509 -in "$PEM" -outform DER | cmp - "$DER"
openssl x509 -inform DER -in "$DER" -checkend 0 -noout
fp="$(openssl x509 -inform DER -in "$DER" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':')"
[[ "$fp" == "$CERT_FP" ]] || die 'Unexpected Build004 certificate fingerprint.'
HASH_ALGO="$(sed -n 's/^CONFIG_MODULE_SIG_HASH="\([^"]*\)"/\1/p' "$REF/.config")"
[[ "$HASH_ALGO" == sha512 ]] || die 'Expected Build004 SHA-512 signature digest.'

T="$(mktemp -d)"
STAGE=''
cleanup(){ rm -rf -- "$T"; if [[ -n "$STAGE" ]]; then rm -rf -- "$STAGE"; fi; }
trap cleanup EXIT
modprobe --show-modversions "$OLD" | LC_ALL=C sort > "$T/original.modversions"
modinfo -F alias "$OLD" | LC_ALL=C sort > "$T/original.alias"
modinfo -F depends "$OLD" | tr ',' '\n' | LC_ALL=C sort > "$T/original.depends"
modinfo -F vermagic "$OLD" > "$T/vermagic"
modinfo -F srcversion "$OLD" > "$T/original.srcversion"

# The old N001 workspace predates the automated BUILD-OK marker. Retain the
# original stock verifier's byte-for-byte source comparison.
python3 - "$KERNEL_ROOT" "$BUILD004_COMMIT" "$STOCK/src" <<'PY'
import hashlib, pathlib, subprocess, sys
repo, commit, dest = sys.argv[1:]
records = subprocess.check_output(["git", "-C", repo, "ls-tree", "-r", "-z", commit, "--", "drivers/gpu/drm/nouveau"]).split(b"\0")
n = 0
for rec in records:
    if not rec:
        continue
    meta, name = rec.split(b"\t", 1)
    mode, kind, expected = meta.split()
    f = pathlib.Path(dest) / name.decode()
    if kind != b"blob" or mode == b"120000" or f.is_symlink() or not f.is_file():
        sys.exit(f"Unexpected tracked file: {f}")
    data = f.read_bytes()
    actual = hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()
    if actual.encode() != expected:
        sys.exit(f"Stock source mismatch: {f}")
    n += 1
if n != 1308:
    sys.exit(f"Unexpected reference blob count: {n}")
print(f"{n} stock source blobs match Build004.")
PY
for v in "${variants[@]}"; do
    echo "=== Verify $v ==="
    choose_variant "$v"
    if [[ "$v" == stock ]]; then
        WORK="$STOCK"
        SRC="$WORK/src"
        HDR="$WORK/headers/usr/src/linux-headers-$REFERENCE_RELEASE"
        cmp "$REF/.config" "$HDR/.config"
        cmp "$REF/Module.symvers" "$HDR/Module.symvers"
        [[ "$(awk '$2=="UTS_RELEASE" {print $3}' "$HDR/include/generated/utsrelease.h")" == "\"$REFERENCE_RELEASE\"" ]] || die 'Stock header release mismatch.'
        source_commit[$v]="$BUILD004_COMMIT"
        upstream[$v]='none'
    else
        [[ -f "$WORK/PREPARED" && -f "$WORK/BUILD-OK" ]] || die "Variant not built and validated: $v"
        [[ "$(cat "$WORK/variant")" == "$v" &&
           "$(cat "$WORK/kernel-commit")" == "$BUILD004_COMMIT" &&
           "$(cat "$WORK/upstream-commit")" == "$PIN" ]] || die "Variant provenance mismatch: $v"
        check_headers
        [[ "$(local_git rev-parse HEAD)" == "$(cat "$WORK/prepared-commit")" ]] || die "Prepared commit changed: $v"
        local_git diff --quiet && local_git diff --cached --quiet || die "Tracked source modified: $v"
        [[ "$(local_git rev-parse "$(cat "$WORK/local-base-commit"):$DRIVER")" == \
           "$(git -C "$KERNEL_ROOT" rev-parse "$BUILD004_COMMIT:$DRIVER")" ]] || die "Driver baseline mismatch: $v"
        (cd "$SRC/$DRIVER"; sha256sum --strict -c "$WORK/module-sha256")
        (cd "$WORK/queue"; sha256sum --strict -c "$WORK/patch-sha256")
        if [[ "$v" == gpuchef-diagnostics ]]; then
            # Reconstruct the approved local patch from the archived Build004
            # baseline in a private Git index, without changing the source or
            # its real index. Reject additional or missing driver changes.
            patch="$PROJECT_ROOT/patches/nouveau/0001-gf117-thermal-diagnostics.patch"
            cmp "$patch" "$WORK/queue/0001-gf117-thermal-diagnostics.patch"
            base="$(cat "$WORK/local-base-commit")"
            index="$T/n004-index"
            GIT_INDEX_FILE="$index" local_git read-tree "$base"
            GIT_INDEX_FILE="$index" local_git apply --cached --check -- "$patch"
            GIT_INDEX_FILE="$index" local_git apply --cached -- "$patch"
            [[ "$(GIT_INDEX_FILE="$index" local_git write-tree)" == "$(local_git rev-parse 'HEAD^{tree}')" ]] ||
                die 'N004 source tree does not match the approved diagnostics patch.'
            echo 'N004 source matches Build004 plus the local thermal diagnostics patch.'
        fi
        source_commit[$v]="$(local_git rev-parse HEAD)"
        upstream[$v]="${PIN:-none}"
    fi
    work[$v]="$WORK"
    M="$SRC/$DRIVER/nouveau.ko"
    [[ -s "$M" && ! -L "$M" ]] || die "Missing raw module: $v"
    [[ "$(modinfo -F name "$M")" == nouveau && "$(modinfo -F vermagic "$M")" == "$(cat "$T/vermagic")" ]] || die "Module metadata mismatch: $v"
    [[ -z "$(modinfo -F signer "$M")" ]] || die "Expected unsigned raw module: $v"
    modprobe --show-modversions "$M" | LC_ALL=C sort > "$T/$v.modversions"
    python3 "$HERE/check-abi.py" "$REF/Module.symvers" "$T/original.modversions" "$T/$v.modversions" "${count[$v]}"
    if [[ "$v" != stock ]]; then
        cmp "$T/$v.modversions" "$WORK/variant.modversions"
    fi
    modinfo -F alias "$M" | LC_ALL=C sort | cmp - "$T/original.alias"
    modinfo -F depends "$M" | tr ',' '\n' | LC_ALL=C sort | cmp - "$T/original.depends"
    readelf -SW "$M" > "$T/$v.elf"
    for sec in '__versions' '\.BTF' '\.BTF\.base'; do
        grep -Eq " $sec " "$T/$v.elf" || die "Missing ELF section $sec: $v"
    done
    module[$v]="$M"
    sourceversion[$v]="$(modinfo -F srcversion "$M")"
    [[ "${sourceversion[$v]}" =~ ^[[:xdigit:]]{23,24}$ ]] || die "Missing srcversion: $v"
    raw_hash[$v]="$(sha256sum "$M" | cut -d' ' -f1)"
    echo "$v: ${sourceversion[$v]} | ${raw_hash[$v]}"
done
[[ "$(printf '%s\n' "$(cat "$T/original.srcversion")" "${sourceversion[@]}" | LC_ALL=C sort -u | wc -l)" -eq $((${#variants[@]} + 1)) ]] || die 'Driver srcversions are not distinct; review before switching.'
echo "Target: $DEST"
echo 'Verified all four existing builds; full hardware qualification remains pending.'
[[ "$MODE" == --create ]] || { echo 'Check only: no signatures or deployment created.'; exit 0; }
[[ ! -e "$DEST" && ! -L "$DEST" ]] || die "Refusing to overwrite $DEST. Archive it explicitly first."
[[ -t 0 || -r /dev/tty ]] || die 'Signing requires a local terminal.'
SIGN_PIN="${KBUILD_SIGN_PIN:-}"
unset KBUILD_SIGN_PIN
if [[ -z "$SIGN_PIN" ]]; then
    read -r -s -p 'GPU-Chef signing passphrase: ' SIGN_PIN </dev/tty
    echo
fi
KBUILD_SIGN_PIN="$SIGN_PIN" openssl pkey -in "$KEY" -passin env:KBUILD_SIGN_PIN -pubout -outform DER > "$T/key-public.der"
openssl x509 -in "$PEM" -pubkey -noout | openssl pkey -pubin -outform DER > "$T/cert-public.der"
cmp "$T/key-public.der" "$T/cert-public.der"
mkdir -p "$COMMON/nouveau"
STAGE="$(mktemp -d "$COMMON/nouveau/.selector-stage-XXXXXX")"
mkdir -p "$STAGE/reference" "$STAGE/scripts"
cp "$DER" "$STAGE/gpuchef-boot.cert.der"
cp "$REF/Module.symvers" "$STAGE/reference/Module.symvers"
cp "$T"/original.{modversions,srcversion,alias,depends} "$T/vermagic" "$STAGE/reference/"
printf '%s\n' "$BUILD004_COMMIT" > "$STAGE/reference/source-commit"
mp="$PKG/linux-modules-${REFERENCE_RELEASE}_${REFERENCE_VERSION}_amd64.deb"
dpkg-deb -x "$mp" "$T/pkg"
mapfile -d '' -t candidates < <(find "$T/pkg" -type f -path "*/lib/modules/$REFERENCE_RELEASE/kernel/drivers/gpu/drm/nouveau/nouveau.ko*" -print0)
[[ ${#candidates[@]} == 1 ]] || die 'Expected exactly one packaged original Nouveau module.'
(cd "$(dirname "${candidates[0]}")"; sha256sum "$(basename "${candidates[0]}")") > "$STAGE/reference/original.sha256"
printf 'variant\tsrcversion\timports\tlocal_source_commit\tupstream_commit\traw_sha256\n' > "$STAGE/reference/variants.tsv"
for v in "${variants[@]}"; do
    dest="$STAGE/modules/$v/nouveau.ko"
    mkdir -p "$(dirname "$dest")"
    cp "${module[$v]}" "$dest"
    [[ "$(sha256sum "$dest" | cut -d' ' -f1)" == "${raw_hash[$v]}" ]] || die "Raw module changed after review: $v"
    strip --strip-debug "$dest"
    readelf -SW "$dest" > "$T/stripped.elf"
    for sec in '__versions' '\.BTF' '\.BTF\.base'; do
        grep -Eq " $sec " "$T/stripped.elf" || die "Strip lost $sec: $v"
    done
    modprobe --show-modversions "$dest" | LC_ALL=C sort | cmp - "$T/$v.modversions"
    [[ "$(modinfo -F srcversion "$dest")" == "${sourceversion[$v]}" ]] || die "Strip changed srcversion: $v"
    KBUILD_SIGN_PIN="$SIGN_PIN" "$REF/scripts/sign-file" "$HASH_ALGO" "$KEY" "$DER" "$dest"
    python3 "$HERE/verify-signature.py" "$dest" "$DER"
    cp "$T/$v.modversions" "$STAGE/reference/"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$v" "${sourceversion[$v]}" "${count[$v]}" "${source_commit[$v]}" "${upstream[$v]}" "${raw_hash[$v]}" >> "$STAGE/reference/variants.tsv"
done
unset SIGN_PIN
install -m 0755 "$HERE/select-variants.sh" "$STAGE/scripts/select.sh"
install -m 0755 "$HERE/verify-signature.py" "$HERE/check-abi.py" "$STAGE/scripts/"
cp "$PROJECT_ROOT/nouveau/docs/SELECTOR.md" "$STAGE/README.md"
chmod -R u+rwX,go+rX "$STAGE"
(cd "$STAGE"; sha256sum gpuchef-boot.cert.der modules/*/nouveau.ko reference/* scripts/* README.md > SHA256SUMS; sha256sum --strict -c SHA256SUMS)
# No-clobber publication: retain an existing deployment if another run won the race.
mv -nT "$STAGE" "$DEST"
[[ ! -e "$STAGE" ]] || die 'Destination appeared during staging; no overwrite.'
STAGE=''
echo "USB-ready shared selector: $DEST"
echo 'No module installed; no source, kernel, original deployment or initramfs changed.'
