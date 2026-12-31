#!/usr/bin/env bash
# Build004 stock only. No signing/installation of kernel packages.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../scripts/lib/reference.sh"
as_user
MODE="${1:---check}"
[[ $# -eq 2 && ( "$MODE" == --check || "$MODE" == --create ) ]] || die 'Usage: prepare-deploy.sh {--check|--create} nouveau/work/N001-stock-XXXXXX'
WORK="$(realpath -e -- "$2")"
case "$WORK" in "$PROJECT_ROOT"/nouveau/work/N001-stock-*) ;; *) die 'Expected isolated N001 stock workspace.';; esac
SRC="$WORK/src/drivers/gpu/drm/nouveau"
MOD="$SRC/nouveau.ko"
REF="$KERNEL_ROOT/debian/build/build-generic"
OLD="$REF/drivers/gpu/drm/nouveau/nouveau.ko"
HDR="$WORK/headers/usr/src/linux-headers-$REFERENCE_RELEASE"
PKG="$PROJECT_ROOT/packages/build004-signed"
KEY="$PROJECT_ROOT/keys/gpuchef-boot.key.pem"
PEM="$PROJECT_ROOT/keys/gpuchef-boot.cert.pem"
DER="$PROJECT_ROOT/keys/gpuchef-boot.cert.der"
DEST="$PROJECT_ROOT/deploy/gpu-chef/nouveau/N001"
HERE="$PROJECT_ROOT/nouveau/scripts/deploy"
check_kernel
[[ "$(git -C "$KERNEL_ROOT" rev-parse HEAD)" == "$BUILD004_COMMIT" ]] || die 'Kernel source not at Build004 reference.'
for f in "$MOD" "$OLD" "$REF/.config" "$REF/Module.symvers" "$REF/include/generated/utsrelease.h" "$HDR/.config" "$HDR/Module.symvers" "$KEY" "$PEM" "$DER" "$PKG/gpuchef-boot.cert.der"; do
    [[ -s "$f" && ! -L "$f" ]] || die "Missing or unexpected symlink: $f"
done
test -x "$REF/scripts/sign-file" || die 'Missing scripts/sign-file.'
# Pin the three observations from Build004, then compare the staged headers.
(cd "$REF"; sha256sum --strict -c <<'HASHES'
d960fc2c2c27eed6681094e65bc058d461c20abcae0e33a64f4370d4cac66561  .config
3558c2fc3a439b3f8806533559bb9d5bfb12efb7751f62ed32e2d44999cd941c  Module.symvers
4773dc9a09e644f692d9f23da415c2c9273743cec7d9ad8a9e49dd9cc4c55b61  include/generated/utsrelease.h
HASHES
)
cmp "$REF/.config" "$HDR/.config"
cmp "$REF/Module.symvers" "$HDR/Module.symvers"
[[ "$(awk '$2 == "UTS_RELEASE" {print $3}' "$HDR/include/generated/utsrelease.h")" == "\"$REFERENCE_RELEASE\"" ]] || die 'Header release mismatch.'
bash "$PROJECT_ROOT/scripts/deploy/verify-packages.sh" "$PKG"
cmp "$DER" "$PKG/gpuchef-boot.cert.der"
openssl x509 -in "$PEM" -outform DER | cmp - "$DER"
openssl x509 -inform DER -in "$DER" -checkend 0 -noout
openssl x509 -inform DER -in "$DER" -noout -subject -fingerprint -sha256
# No private-key bytes leave openssl; the pair is verified in --create.
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
# Confirm each tracked source blob in the isolated copy matches the pinned Git commit.
python3 - "$KERNEL_ROOT" "$BUILD004_COMMIT" "$WORK/src" <<'PY'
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
        sys.exit(f"Source mismatch: {f}")
    n += 1
if not n:
    sys.exit("No source files checked")
print(f"{n} tracked Nouveau source blobs match Build004.")
PY
[[ "$(modinfo -F name "$MOD")" == nouveau ]] || die 'Not a nouveau module.'
[[ "$(modinfo -F vermagic "$MOD")" == "$(modinfo -F vermagic "$OLD")" ]] || die 'Vermagic mismatch.'
[[ -z "$(modinfo -F signer "$MOD")" ]] || die 'Expected unsigned build artifact; do not strip a signed module.'
modprobe --show-modversions "$OLD" | LC_ALL=C sort > "$T/original.modversions"
modprobe --show-modversions "$MOD" | LC_ALL=C sort > "$T/stock.modversions"
[[ "$(wc -l < "$T/original.modversions")" -eq 670 ]] || die 'Unexpected Build004 symbol count.'
cmp "$T/original.modversions" "$T/stock.modversions"
modinfo -F depends "$OLD" | tr ',' '\n' | LC_ALL=C sort > "$T/old-depends"
modinfo -F depends "$MOD" | tr ',' '\n' | LC_ALL=C sort > "$T/new-depends"
cmp "$T/old-depends" "$T/new-depends"
modinfo -F alias "$OLD" | LC_ALL=C sort > "$T/old-alias"
modinfo -F alias "$MOD" | LC_ALL=C sort > "$T/new-alias"
cmp "$T/old-alias" "$T/new-alias"
HASH_ALGO="$(sed -n 's/^CONFIG_MODULE_SIG_HASH="\([^"]*\)"/\1/p' "$REF/.config")"
[[ "$HASH_ALGO" =~ ^sha(256|384|512)$ ]] || die "Unexpected configured signing digest: $HASH_ALGO"
echo "Verified: release, configuration, source blobs, 670 symbol CRCs, aliases, dependencies."
echo "Original srcversion: $(modinfo -F srcversion "$OLD")"
echo "N001 srcversion: $(modinfo -F srcversion "$MOD")"
echo "Signing digest: $HASH_ALGO"
echo "Target: $DEST"
[[ "$MODE" == --create ]] || { echo 'Check only: no signature or deployment created.'; exit 0; }
[[ ! -e "$DEST" && ! -L "$DEST" ]] || die "Refusing to overwrite $DEST."
# Validate key pair directly; do not emit or copy private material.
# Read the private-key passphrase once.
N001_SIGN_PIN="${KBUILD_SIGN_PIN:-}"
unset KBUILD_SIGN_PIN

if [[ -z "$N001_SIGN_PIN" ]]; then
    read -r -s -p "GPU-Chef signing passphrase: " N001_SIGN_PIN </dev/tty
    echo
fi

KBUILD_SIGN_PIN="$N001_SIGN_PIN" openssl pkey \
    -in "$KEY" \
    -passin env:KBUILD_SIGN_PIN \
    -pubout -outform DER > "$T/key-public.der"
openssl x509 -in "$PEM" -pubkey -noout | openssl pkey -pubin -outform DER > "$T/cert-public.der"
cmp "$T/key-public.der" "$T/cert-public.der"
mkdir -p "$PROJECT_ROOT/deploy/gpu-chef/nouveau"
STAGE="$(mktemp -d "$PROJECT_ROOT/deploy/gpu-chef/nouveau/.N001-stage-XXXXXX")"
trap 'rm -rf -- "$T" "$STAGE"' EXIT
mkdir -p "$STAGE/modules/stock" "$STAGE/reference" "$STAGE/scripts"
cp "$DER" "$STAGE/gpuchef-boot.cert.der"
cp "$T/original.modversions" "$STAGE/reference/original.modversions"
printf '%s\n' "$(modinfo -F vermagic "$OLD")" > "$STAGE/reference/vermagic"
printf '%s\n' "$BUILD004_COMMIT" > "$STAGE/reference/source-commit"
# Extract original package once so laptop checks its installed module byte-for-byte.
mp="$PKG/linux-modules-${REFERENCE_RELEASE}_${REFERENCE_VERSION}_amd64.deb"
[[ -f "$mp" ]] || die 'Missing exact Build004 module package.'
dpkg-deb -x "$mp" "$T/pkg"
mapfile -d '' -t candidates < <(find "$T/pkg" -type f -path "*/lib/modules/$REFERENCE_RELEASE/kernel/drivers/gpu/drm/nouveau/nouveau.ko*" -print0)
[[ ${#candidates[@]} -eq 1 ]] || die 'Expected exactly one packaged original Nouveau module.'
(cd "$(dirname "${candidates[0]}")"; sha256sum "$(basename "${candidates[0]}")") > "$STAGE/reference/original.sha256"
# Keep the raw 240 MiB build unchanged. Strip DWARF only on the deployment copy.
cp "$MOD" "$STAGE/modules/stock/nouveau.ko"
strip --strip-debug "$STAGE/modules/stock/nouveau.ko"
readelf -SW "$STAGE/modules/stock/nouveau.ko" > "$T/sections"
grep -q ' \.BTF ' "$T/sections" || die 'BTF lost during stripping.'
grep -q ' \.BTF.base ' "$T/sections" || die 'BTF base lost during stripping.'
grep -q ' __versions ' "$T/sections" || die 'Symbol versions lost during stripping.'
modprobe --show-modversions "$STAGE/modules/stock/nouveau.ko" | LC_ALL=C sort > "$T/stripped.modversions"
cmp "$T/original.modversions" "$T/stripped.modversions"
KBUILD_SIGN_PIN="$N001_SIGN_PIN" \
    "$REF/scripts/sign-file" "$HASH_ALGO" "$KEY" "$DER" \
    "$STAGE/modules/stock/nouveau.ko"

unset N001_SIGN_PIN
python3 "$HERE/verify-signature.py" "$STAGE/modules/stock/nouveau.ko" "$STAGE/gpuchef-boot.cert.der"
install -m 0755 "$HERE/select.sh" "$STAGE/scripts/select.sh"
install -m 0755 "$HERE/verify-signature.py" "$STAGE/scripts/verify-signature.py"
cp "$PROJECT_ROOT/nouveau/docs/N001-DEPLOY.md" "$STAGE/README.md"
(cd "$STAGE"; sha256sum gpuchef-boot.cert.der modules/stock/nouveau.ko reference/* scripts/* README.md > SHA256SUMS; sha256sum --strict -c SHA256SUMS)
mv -T -- "$STAGE" "$DEST"
echo "USB-ready Nouveau deployment: $DEST"
echo "No installation or reboot performed."
