#!/usr/bin/env bash
# Run only on the HP target. Does not unload the live driver or reboot.
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
REL=7.0.0-999-generic
VER='7.0.0-999.61~24.04.1'
MODROOT="/lib/modules/$REL"
OVDIR="$MODROOT/updates/gpuchef"
OVERRIDE="$OVDIR/nouveau.ko"
INITRD="/boot/initrd.img-$REL"
MODE="${1:---status}"
VARIANT="${2:-stock}"
die(){ echo "Error: $*" >&2; exit 1; }
usage(){ echo 'Usage: select.sh --status | --check {stock|original} | --apply {stock|original}'; }
status(){
    echo "Target: $REL; running: $(uname -r)"
    echo "Next boot selection (modinfo):"
    modinfo -k "$REL" -n nouveau || true
    if [[ -d /sys/module/nouveau ]]; then
        echo "Nouveau currently loaded."
        if [[ -r /sys/module/nouveau/srcversion ]]; then
            printf 'Running srcversion: '; cat /sys/module/nouveau/srcversion
        fi
    else
        echo "Nouveau not currently loaded."
    fi
    echo "Managed override: $OVERRIDE"
    if [[ -f "$OVERRIDE" ]]; then
        modinfo "$OVERRIDE" | grep -E '^(name|srcversion|vermagic|signer):' || true
    else
        echo 'No managed override.'
    fi
    echo "Kernel taint: $(cat /proc/sys/kernel/tainted)"
}
if [[ "$MODE" == --status && $# -le 1 ]]; then status; exit 0; fi
[[ $# -eq 2 && ( "$MODE" == --check || "$MODE" == --apply ) ]] || { usage; exit 2; }
# Future variants must be separately reviewed and packaged before enabling them.
[[ "$VARIANT" == stock || "$VARIANT" == original ]] || die 'Only reviewed N001 stock and original are enabled.'
[[ $EUID -eq 0 ]] || die 'Run with sudo on the test laptop.'
[[ "$(dpkg --print-architecture)" == amd64 ]] || die 'Expected amd64.'
DMI="$(cat /sys/class/dmi/id/product_name)"
[[ "$DMI" == 'HP 15 Notebook PC' ]] || die "Unexpected laptop: $DMI"
GPU=/sys/bus/pci/devices/0000:09:00.0
for pair in 'vendor 0x10de' 'device 0x1140' 'subsystem_vendor 0x103c' 'subsystem_device 0x2212'; do
    read -r field value <<< "$pair"
    [[ -r "$GPU/$field" && "$(cat "$GPU/$field")" == "$value" ]] || die "GPU identity mismatch: $field"
done
[[ "$(dpkg-query -W -f='${Version}' "linux-modules-$REL")" == "$VER" ]] || die 'Build004 module package version mismatch.'
[[ -f "$INITRD" && ! -L "$INITRD" ]] || die 'Target initramfs missing or unexpected symlink.'
# SHA256SUMS is a transport integrity check, not a substitute for certificate verification.
(cd "$ROOT"; sha256sum --strict -c SHA256SUMS)
read -r EXPECTED ORIGINAL_NAME EXTRA < "$ROOT/reference/original.sha256"
[[ "$EXPECTED" =~ ^[0-9a-f]{64}$ && "$ORIGINAL_NAME" =~ ^nouveau\.ko(\.(zst|xz|gz))?$ && -z "${EXTRA:-}" ]] || die 'Invalid original-module manifest.'
ORIGINAL="$MODROOT/kernel/drivers/gpu/drm/nouveau/$ORIGINAL_NAME"
[[ -f "$ORIGINAL" && ! -L "$ORIGINAL" ]] || die 'Packaged original Nouveau module missing.'
[[ "$(sha256sum "$ORIGINAL" | cut -d' ' -f1)" == "$EXPECTED" ]] || die 'Original module differs from Build004 package; do not overwrite or restore blindly.'
[[ ! -L "$OVDIR" && ! -L "$OVERRIDE" && ( ! -e "$OVERRIDE" || -f "$OVERRIDE" ) ]] || die 'Unsafe managed override path.'
CURRENT="$(modinfo -k "$REL" -n nouveau)"
CURRENT="$(realpath -e "$CURRENT")"
ORIGINAL_REAL="$(realpath -e "$ORIGINAL")"
if [[ "$CURRENT" != "$ORIGINAL_REAL" ]]; then
    [[ -f "$OVERRIDE" && "$CURRENT" == "$(realpath -e "$OVERRIDE")" ]] || die "Unexpected third-party override: $CURRENT"
fi
if [[ "$VARIANT" == stock ]]; then
    [[ "$(uname -r)" == "$REL" ]] || die 'Stock installation requires running Build004.'
    SB="$(mokutil --sb-state)"
    echo "$SB"
    grep -qi 'SecureBoot enabled' <<< "$SB" || die 'Secure Boot must remain enabled.'
    CERT="$ROOT/gpuchef-boot.cert.der"
    ENROLLED="$(mokutil --test-key "$CERT" 2>&1)" || die "$ENROLLED"
    echo "$ENROLLED"
    grep -qi 'is already enrolled' <<< "$ENROLLED" || die 'MOK enrollment not confirmed. Stop; do not disable Secure Boot.'
    MODULE="$ROOT/modules/stock/nouveau.ko"
    [[ "$(modinfo -F name "$MODULE")" == nouveau ]] || die 'Wrong module name.'
    [[ "$(modinfo -F vermagic "$MODULE")" == "$(cat "$ROOT/reference/vermagic")" ]] || die 'Module vermagic mismatch.'
    T="$(mktemp -d)"
    trap 'rm -rf -- "$T"' EXIT
    modprobe --show-modversions "$MODULE" | LC_ALL=C sort > "$T/stock.modversions"
    cmp "$T/stock.modversions" "$ROOT/reference/original.modversions"
    python3 "$ROOT/scripts/verify-signature.py" "$MODULE" "$CERT"
    rm -rf -- "$T"; trap - EXIT
    # Requires an actual bootable fallback to be verified by the operator.
    fallback=0
    for image in /boot/vmlinuz-*; do
        other="${image##*/vmlinuz-}"
        if [[ "$other" != "$REL" && -f "$image" && -f "/boot/initrd.img-$other" ]]; then
            echo "Alternative kernel/initramfs present: $other"
            fallback=1
        fi
    done
    [[ $fallback == 1 ]] || die 'No other bootable kernel/initramfs pair found.'
fi
status
[[ "$MODE" == --apply ]] || { echo "Check complete for $VARIANT. No files modified."; exit 0; }
echo 'The active driver will not be unloaded. Keep a known working GRUB fallback available.'
if [[ "$VARIANT" == stock ]]; then
    echo 'Confirm that the alternate boot entry or Build004 with module_blacklist=nouveau has been verified.'
fi
read -r -p "Type $VARIANT to change the next boot selection: " confirmation
[[ "$confirmation" == "$VARIANT" ]] || die 'Cancelled.'
mkdir -p /run/lock
exec 9>/run/lock/gpuchef-nouveau.lock
flock -n 9 || die 'Another GPU-Chef module switch is in progress.'
# Back up initramfs and the existing managed override before touching anything.
BACKUP_ROOT="/var/backups/gpuchef/nouveau/$REL"
mkdir -p "$BACKUP_ROOT"
BACKUP="$(mktemp -d "$BACKUP_ROOT/switch-$(date +%Y%m%d-%H%M%S)-XXXXXX")"
chmod 0700 "$BACKUP"
cp --reflink=auto -p "$INITRD" "$BACKUP/initrd.img"
lsinitramfs "$INITRD" > "$BACKUP/initramfs-before.list"
if [[ -f "$OVERRIDE" ]]; then
    cp -p "$OVERRIDE" "$BACKUP/previous-nouveau.ko"
    printf 'present\n' > "$BACKUP/override-state"
else
    printf 'absent\n' > "$BACKUP/override-state"
fi
echo "Backup: $BACKUP"
mkdir -p "$OVDIR"
changed=1
temp_module=''
restore_on_error(){
    rc=$?
    trap - EXIT
    set +e
    if [[ -n "$temp_module" ]]; then rm -f -- "$temp_module"; fi
    if [[ "$changed" == 1 ]]; then
        echo "Switch failed; restoring prior module selection and initramfs." >&2
        failed=0
        if [[ -f "$BACKUP/previous-nouveau.ko" ]]; then
            cp -p "$BACKUP/previous-nouveau.ko" "$OVERRIDE" || failed=1
        else
            rm -f -- "$OVERRIDE" || failed=1
        fi
        depmod -a "$REL" || failed=1
        tmp_initrd="$(mktemp "/boot/.gpuchef-initrd-XXXXXX")" || failed=1
        if [[ -n "${tmp_initrd:-}" ]]; then
            cp -p "$BACKUP/initrd.img" "$tmp_initrd" && mv -T "$tmp_initrd" "$INITRD" || failed=1
            rm -f -- "$tmp_initrd"
        fi
        if [[ "$failed" == 0 ]]; then
            echo 'Previous selection and initramfs restored.' >&2
        else
            echo "Automatic recovery incomplete. DO NOT reboot. Backup: $BACKUP" >&2
        fi
    fi
    exit "$rc"
}
trap restore_on_error EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
if [[ "$VARIANT" == stock ]]; then
    temp_module="$(mktemp "$OVDIR/.nouveau-XXXXXX")"
    install -m 0644 "$MODULE" "$temp_module"
    mv -T "$temp_module" "$OVERRIDE"
    temp_module=''
    DESIRED="$(realpath -e "$OVERRIDE")"
else
    rm -f -- "$OVERRIDE"
    DESIRED="$ORIGINAL_REAL"
fi
depmod -a "$REL"
[[ "$(realpath -e "$(modinfo -k "$REL" -n nouveau)")" == "$DESIRED" ]] || die 'depmod did not select the intended module.'
update-initramfs -u -k "$REL"
lsinitramfs "$INITRD" > "$BACKUP/initramfs-after.list"
# Verify the selected module if the initramfs includes Nouveau. If Nouveau was
# present before, require that it still be present after regeneration.
pattern="/lib/modules/$REL/"
before="$(grep -Ec "(/|^)lib/modules/$REL/.*/nouveau\.ko(\.(zst|xz|gz))?$" "$BACKUP/initramfs-before.list" || true)"
after="$(grep -E "(/|^)lib/modules/$REL/.*/nouveau\.ko(\.(zst|xz|gz))?$" "$BACKUP/initramfs-after.list" || true)"
if [[ -n "$after" ]]; then
    [[ "$(printf '%s\n' "$after" | wc -l)" -eq 1 ]] || die 'Multiple Nouveau modules in initramfs.'
    after="/$after"
    if [[ "$VARIANT" == stock ]]; then
        [[ "$after" == *"$pattern"updates/gpuchef/nouveau.ko* ]] || die 'Wrong Nouveau path in initramfs.'
    else
        [[ "$after" == *"$pattern"kernel/drivers/gpu/drm/nouveau/nouveau.ko* ]] || die 'Wrong original path in initramfs.'
    fi
elif [[ "$before" != 0 ]]; then
    die 'Nouveau unexpectedly missing from initramfs.'
fi
changed=0
trap - EXIT INT TERM
echo "Next boot: $VARIANT"
echo "Backup retained: $BACKUP"
status
echo 'No reboot performed. Reboot manually only after reviewing the output.'
