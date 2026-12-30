#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:---check}"
[[ $# -le 1 && ( "$MODE" == --check || "$MODE" == --apply ) ]] || { echo 'Usage: install.sh [--check|--apply]'; exit 2; }
[[ $EUID -ne 0 ]] || { echo 'Run as normal user (sudo invoked only if needed).'; exit 2; }
[[ "$(dpkg --print-architecture)" == amd64 ]] || { echo 'Expected amd64'; exit 1; }
bash "$ROOT/scripts/verify-packages.sh"
shopt -s nullglob
images=("$ROOT/packages"/linux-image-unsigned-*-generic_*.deb)
[[ ${#images[@]} == 1 ]] || { echo 'Expected exactly one image'; exit 1; }
IMAGE="${images[0]}"
KVER="$(dpkg-deb -f "$IMAGE" Package)"
KVER="${KVER#linux-image-unsigned-}"
modules=("$ROOT/packages"/linux-modules-"$KVER"_*.deb)
[[ ${#modules[@]} == 1 ]] || { echo 'Matching modules missing'; exit 1; }
MODULES="${modules[0]}"
[[ "$(dpkg-deb -f "$IMAGE" Version)" == "$(dpkg-deb -f "$MODULES" Version)" ]] || { echo 'Version mismatch'; exit 1; }
CERT="$ROOT/packages/gpuchef-boot.cert.der"
[[ -f "$CERT" ]] || { echo 'Public MOK certificate missing'; exit 1; }
echo "Running: $(uname -r); target: $KVER"
echo "Modules depends: $(dpkg-deb -f "$MODULES" Depends)"
command -v mokutil >/dev/null || { echo 'Install mokutil first.'; exit 1; }
SB="$(mokutil --sb-state 2>&1)"
echo "$SB"
if grep -qi 'SecureBoot enabled' <<< "$SB"; then
    command -v sbverify >/dev/null || { echo 'Install sbsigntool first (sudo apt install sbsigntool).'; exit 1; }
    T="$(mktemp -d)"; trap 'rm -rf -- "$T"' EXIT
    openssl x509 -inform DER -in "$CERT" -out "$T/cert.pem"
    dpkg-deb -x "$IMAGE" "$T/image"
    sbverify --cert "$T/cert.pem" "$T/image/boot/vmlinuz-$KVER"
    ENROLLED="$(mokutil --test-key "$CERT" 2>&1 || true)"
if ! grep -qi 'is already enrolled' <<< "$ENROLLED"; then
    echo "$ENROLLED"
    echo 'Checking enrollment read-only with sudo.'
    ENROLLED="$(sudo mokutil --test-key "$CERT" 2>&1)" || { echo "$ENROLLED"; exit 1; }
fi
echo "$ENROLLED"
grep -qi 'is already enrolled' <<< "$ENROLLED" || { echo 'Certificate enrollment not confirmed; stop.'; exit 1; }
elif ! grep -qi 'SecureBoot disabled' <<< "$SB"; then
    echo 'Unexpected Secure Boot state; manual verification required.'; exit 1
fi
apt-get -s --no-remove install "$MODULES" "$IMAGE"
[[ "$MODE" == --apply ]] || { echo 'Simulation complete. No package installation.'; exit 0; }
[[ "$(cat /sys/class/dmi/id/system-product-name 2>/dev/null || cat /sys/class/dmi/id/product_name 2>/dev/null)" == 'HP 15 Notebook PC' ]] || { echo 'Installation restricted to the HP target laptop.'; exit 1; }
fallback=0
for f in /boot/vmlinuz-*; do
    r="${f##*/vmlinuz-}"; [[ "$r" != "$KVER" && -f "/boot/initrd.img-$r" ]] && fallback=1
done
[[ "$fallback" == 1 ]] || { echo 'No other bootable kernel/initrd pair found.'; exit 1; }
echo 'The existing kernel stays installed. This script does not reboot or change GRUB defaults.'
read -rp "Install $KVER? Type yes: " answer
[[ "$answer" == yes ]] || { echo 'Cancelled'; exit 1; }
sudo apt-get --no-remove install "$MODULES" "$IMAGE"
echo 'Verify the new GRUB entry and reboot manually. Run scripts/test.sh on the new kernel.'
