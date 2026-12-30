#!/usr/bin/env bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "${1:---check}" == "--check" ]]; then
    echo "Signing keys and certificates stay in keys/. Existing signed packages are not replaced."
    echo "Usage: sign.sh build005 (explicit new build ID)"
    exit 0
fi
[[ $# -eq 1 && "$1" =~ ^build[0-9][0-9][0-9]+$ ]] || { echo "Invalid build ID"; exit 2; }
BUILD="$1"
[[ "$EUID" -ne 0 ]] || { echo "Run without sudo"; exit 2; }

SOURCE="$PROJECT_ROOT/packages/$BUILD"
OUTPUT="$PROJECT_ROOT/packages/${BUILD}-signed"

KEY="$PROJECT_ROOT/keys/gpuchef-boot.key.pem"
CERT="$PROJECT_ROOT/keys/gpuchef-boot.cert.pem"
DER="$PROJECT_ROOT/keys/gpuchef-boot.cert.der"

# Verify required files
test -f "$KEY"
test -f "$CERT"
test -f "$DER"
test -d "$SOURCE"
[[ ! -e "$OUTPUT" ]] || { echo "Refusing to overwrite $OUTPUT"; exit 1; }
openssl x509 -in "$CERT" -outform DER | cmp -s - "$DER" || { echo "PEM and DER certificates differ"; exit 1; }

# Find kernel image package
shopt -s nullglob
IMAGES=("$SOURCE"/linux-image-unsigned-*-generic_*.deb)

if [[ ${#IMAGES[@]} -ne 1 ]]; then
    echo "Error: Expected exactly one kernel image package."
    exit 1
fi

PACKAGE="${IMAGES[0]}"
FILENAME="$(basename "$PACKAGE")"

PKGNAME="$(dpkg-deb -f "$PACKAGE" Package)"
KVER="${PKGNAME#linux-image-unsigned-}"

# Working directory
WORK="$(mktemp -d "$PROJECT_ROOT/packages/.sign-XXXXXX")"
trap 'rm -rf -- "$WORK"' EXIT

SIGNED="$WORK/$FILENAME"

echo "GPUChef Secure Boot Signing"
echo "Kernel: $KVER"
echo "Source: $PACKAGE"
echo "Output: $OUTPUT"

# Extract, sign, verify and repackage
fakeroot bash -euo pipefail -c '
    PACKAGE="$1"
    SIGNED="$2"
    WORK="$3"
    KEY="$4"
    CERT="$5"
    KVER="$6"

    ROOT="$WORK/root"
    mkdir -p "$ROOT"

    dpkg-deb -R "$PACKAGE" "$ROOT"

    IMAGE="$ROOT/boot/vmlinuz-$KVER"

    test -f "$IMAGE"

    echo "Signing kernel image..."

    sbsign \
        --key "$KEY" \
        --cert "$CERT" \
        --output "$IMAGE.signed" \
        "$IMAGE"

    echo "Verifying kernel signature..."

    sbverify --cert "$CERT" "$IMAGE.signed"

    chmod --reference="$IMAGE" "$IMAGE.signed"
    chown --reference="$IMAGE" "$IMAGE.signed"

    mv "$IMAGE.signed" "$IMAGE"

    # Update package file checksum
    CHECKSUM=$(md5sum "$IMAGE" | cut -d " " -f 1)

    awk -v sum="$CHECKSUM" -v path="boot/vmlinuz-$KVER" \
        '"'"'
        $2 == path {
            print sum "  " path
            found++
            next
        }
        { print }
        END {
            if (found != 1) exit 1
        }
        '"'"' \
        "$ROOT/DEBIAN/md5sums" > "$ROOT/DEBIAN/md5sums.new"

    mv "$ROOT/DEBIAN/md5sums.new" "$ROOT/DEBIAN/md5sums"

    echo "Creating signed kernel package..."

    dpkg-deb --build "$ROOT" "$SIGNED"

' _ "$PACKAGE" "$SIGNED" "$WORK" "$KEY" "$CERT" "$KVER"

# Copy unchanged packages
mkdir -p "$WORK/out"

cp -a "$SOURCE"/*.deb "$WORK/out/"

# Replace kernel image package in signed build
mv "$SIGNED" "$WORK/out/$FILENAME"

# Include public enrollment certificate only
cp "$DER" "$WORK/out/"

# Generate transport checksums
(
    cd "$WORK/out"
    sha256sum *.deb *.der > SHA256SUMS
)

bash "$PROJECT_ROOT/scripts/deploy/verify-packages.sh" "$WORK/out"
mv -T "$WORK/out" "$OUTPUT"
echo "Signing completed successfully."
echo "Signed packages: $OUTPUT"
