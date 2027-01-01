#!/usr/bin/env bash
# Shared driver selector for the exact HP/Build004 target.
# No live unload, kernel replacement, firmware installation or automatic reboot.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
REL=7.0.0-999-generic
VER='7.0.0-999.61~24.04.1'
REF_COMMIT=51512a652ba2030254811cb1a5467cce265b1a5d
SYMVERS_HASH=3558c2fc3a439b3f8806533559bb9d5bfb12efb7751f62ed32e2d44999cd941c
CERT_FP=72FAD92AD9133099C6597411441D0F3DD4511ABA398EE2DE7D8359B95B5E21CE
# Fixed real paths. No environment-variable overrides for system writes.
SYS=/sys
PROC=/proc
BOOT=/boot
MODROOT="/lib/modules/$REL"
LOCKDIR=/run/lock
BACKUP_ROOT="/var/backups/gpuchef/nouveau/$REL"
OVDIR="$MODROOT/updates/gpuchef"
OVERRIDE="$OVDIR/nouveau.ko"
INITRD="$BOOT/initrd.img-$REL"
variants=(stock nouveau-fix nouveau-dkms-fermi-core gpuchef-diagnostics)
MODE="${1:---status}"
VARIANT="${2:-}"
die(){ echo "Error: $*" >&2; exit 1; }
usage(){
    echo 'Usage: select.sh --status | --check {original|stock|nouveau-fix|nouveau-dkms-fermi-core|gpuchef-diagnostics}'
    echo '       select.sh --apply {original|stock}'
    echo '       select.sh --apply {nouveau-fix|nouveau-dkms-fermi-core|gpuchef-diagnostics} --experimental'
}
status(){
    local v running='' chosen='unknown' path
    echo "Target: $REL; running: $(uname -r)"
    echo 'Next boot selection (modinfo):'
    path="$(modinfo -k "$REL" -n nouveau 2>/dev/null || true)"
    printf '%s\n' "${path:-unavailable}"
    if [[ -f "$OVERRIDE" ]]; then
        for v in "${variants[@]}"; do
            if [[ -f "$ROOT/modules/$v/nouveau.ko" ]] && cmp -s "$OVERRIDE" "$ROOT/modules/$v/nouveau.ko"; then
                chosen="$v"; break
            fi
        done
        echo "Managed override: $chosen ($OVERRIDE)"
        modinfo "$OVERRIDE" | grep -E '^(name|srcversion|vermagic|signer):' || true
    else
        echo 'No managed override.'
        [[ "$path" == */kernel/drivers/gpu/drm/nouveau/nouveau.ko* ]] && chosen=original
    fi
    echo "On-disk selection: $chosen"
    if [[ -d "$SYS/module/nouveau" ]]; then
        if [[ -r "$SYS/module/nouveau/srcversion" ]]; then
            running="$(cat "$SYS/module/nouveau/srcversion")"
            printf 'Running srcversion: %s\n' "$running"
            if [[ -r "$ROOT/reference/original.srcversion" && "$running" == "$(cat "$ROOT/reference/original.srcversion")" ]]; then
                echo 'Running variant: original'
            elif [[ -r "$ROOT/reference/variants.tsv" ]]; then
                awk -F '\t' -v src="$running" 'NR>1 && $2==src {print "Running variant: " $1; found=1} END{if(!found) print "Running variant: unknown"}' "$ROOT/reference/variants.tsv"
            fi
        else
            echo 'Nouveau loaded, srcversion not available.'
        fi
    else
        echo 'Nouveau not currently loaded.'
    fi
    echo "Kernel taint: $(cat "$PROC/sys/kernel/tainted")"
}
if [[ "$MODE" == --status && $# -le 1 ]]; then status; exit 0; fi
[[ ( "$MODE" == --check || "$MODE" == --apply ) && $# -ge 2 && $# -le 3 ]] || { usage; exit 2; }
experimental=0
case "$VARIANT" in
    original) expected_count=0 ;;
    stock) expected_count=670 ;;
    nouveau-fix) expected_count=679; experimental=1 ;;
    nouveau-dkms-fermi-core) expected_count=682; experimental=1 ;;
    gpuchef-diagnostics) expected_count=670; experimental=1 ;;
    *) die 'Unknown variant. The full N003 and incomplete Fermi profile are not supported.' ;;
esac
if [[ "$MODE" == --apply && "$experimental" == 1 ]]; then
    [[ $# == 3 && "$3" == --experimental ]] || die 'Experimental apply requires --experimental. Run --check first.'
else
    [[ $# == 2 ]] || { usage; exit 2; }
fi
[[ $EUID -eq 0 ]] || die 'Run with sudo on the test laptop.'
[[ "$(dpkg --print-architecture)" == amd64 ]] || die 'Expected amd64.'
DMI="$(cat "$SYS/class/dmi/id/product_name")"
[[ "$DMI" == 'HP 15 Notebook PC' ]] || die "Unexpected laptop: $DMI"
GPU="$SYS/bus/pci/devices/0000:09:00.0"
for pair in 'vendor 0x10de' 'device 0x1140' 'subsystem_vendor 0x103c' 'subsystem_device 0x2212'; do
    read -r field value <<< "$pair"
    [[ -r "$GPU/$field" && "$(cat "$GPU/$field")" == "$value" ]] || die "GPU identity mismatch: $field"
done
[[ "$(dpkg-query -W -f='${Version}' "linux-modules-$REL")" == "$VER" ]] || die 'Build004 module package version mismatch.'
[[ -f "$INITRD" && ! -L "$INITRD" ]] || die 'Target initramfs missing or unexpected symlink.'
# Acquire the lock before apply-mode preflight, to avoid stale selection checks.
if [[ "$MODE" == --apply ]]; then
    mkdir -p "$LOCKDIR"
    exec 9>"$LOCKDIR/gpuchef-nouveau.lock"
    flock -n 9 || die 'Another GPU-Chef module switch is in progress.'
fi
# Recovery must remain possible if a candidate module is missing or corrupted.
if [[ "$VARIANT" == original ]]; then
    manifest="$(awk '$2=="reference/original.sha256" {print}' "$ROOT/SHA256SUMS")"
    [[ "$(printf '%s\n' "$manifest" | wc -l)" -eq 1 && -n "$manifest" ]] || die 'Original reference manifest missing/ambiguous.'
    (cd "$ROOT"; printf '%s\n' "$manifest" | sha256sum --strict -c -)
else
    (cd "$ROOT"; sha256sum --strict -c SHA256SUMS)
fi
read -r EXPECTED ORIGINAL_NAME EXTRA < "$ROOT/reference/original.sha256"
[[ "$EXPECTED" =~ ^[0-9a-f]{64}$ && "$ORIGINAL_NAME" =~ ^nouveau\.ko(\.(zst|xz|gz))?$ && -z "${EXTRA:-}" ]] || die 'Invalid original-module manifest.'
ORIGINAL="$MODROOT/kernel/drivers/gpu/drm/nouveau/$ORIGINAL_NAME"
[[ -f "$ORIGINAL" && ! -L "$ORIGINAL" ]] || die 'Packaged original Nouveau module missing.'
[[ "$(sha256sum "$ORIGINAL" | cut -d' ' -f1)" == "$EXPECTED" ]] || die 'Original module differs from Build004 package.'
[[ ! -L "$OVDIR" && ! -L "$OVERRIDE" && ( ! -e "$OVERRIDE" || -f "$OVERRIDE" ) ]] || die 'Unsafe managed override path.'
CURRENT="$(realpath -e "$(modinfo -k "$REL" -n nouveau)")"
ORIGINAL_REAL="$(realpath -e "$ORIGINAL")"
if [[ "$CURRENT" != "$ORIGINAL_REAL" ]]; then
    [[ -f "$OVERRIDE" && "$CURRENT" == "$(realpath -e "$OVERRIDE")" ]] || die "Unexpected third-party override: $CURRENT"
fi
T=''
if [[ "$VARIANT" != original ]]; then
    [[ "$(uname -r)" == "$REL" ]] || die 'Module installation requires running Build004.'
    SB="$(mokutil --sb-state)"
    echo "$SB"
    grep -Fqx 'SecureBoot enabled' <<< "$SB" || die 'Secure Boot must remain enabled.'
    grep -Eq '\[(integrity|confidentiality)\]' "$SYS/kernel/security/lockdown" || die 'Expected kernel lockdown.'
    CERT="$ROOT/gpuchef-boot.cert.der"
    fp="$(openssl x509 -inform DER -in "$CERT" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':')"
    [[ "$fp" == "$CERT_FP" ]] || die 'Unexpected Build004 certificate.'
    # mokutil can return nonzero even for the positive enrollment message.
    ENROLLED="$(mokutil --test-key "$CERT" 2>&1 || true)"
    echo "$ENROLLED"
    grep -Fqx -- "$CERT is already enrolled" <<< "$ENROLLED" || die 'MOK enrollment not confirmed. Stop; do not re-enroll or disable Secure Boot blindly.'
    [[ "$(cat "$ROOT/reference/source-commit")" == "$REF_COMMIT" ]] || die 'Unexpected reference commit.'
    [[ "$(sha256sum "$ROOT/reference/Module.symvers" | cut -d' ' -f1)" == "$SYMVERS_HASH" ]] || die 'Reference symbol table hash mismatch.'
    MODULE="$ROOT/modules/$VARIANT/nouveau.ko"
    [[ -s "$MODULE" && ! -L "$MODULE" ]] || die 'Missing selected module.'
    [[ "$(modinfo -F name "$MODULE")" == nouveau ]] || die 'Wrong module name.'
    [[ "$(modinfo -F vermagic "$MODULE")" == "$(cat "$ROOT/reference/vermagic")" ]] || die 'Module vermagic mismatch.'
    row="$(awk -F '\t' -v v="$VARIANT" 'NR>1 && $1==v {print $2 "\t" $3}' "$ROOT/reference/variants.tsv")"
    [[ "$(printf '%s\n' "$row" | wc -l)" -eq 1 ]] || die 'Ambiguous variant metadata.'
    read -r srcver imports extra <<< "$row"
    [[ "$srcver" =~ ^[[:xdigit:]]{23,24}$ && "$imports" == "$expected_count" && -z "${extra:-}" ]] || die 'Invalid variant metadata.'
    [[ "$(modinfo -F srcversion "$MODULE")" == "$srcver" ]] || die 'Module srcversion mismatch.'
    T="$(mktemp -d)"
    trap 'rm -rf -- "$T"' EXIT
    modprobe --show-modversions "$MODULE" | LC_ALL=C sort > "$T/candidate.modversions"
    cmp "$T/candidate.modversions" "$ROOT/reference/$VARIANT.modversions"
    python3 "$ROOT/scripts/check-abi.py" "$ROOT/reference/Module.symvers" "$ROOT/reference/original.modversions" "$T/candidate.modversions" "$expected_count"
    modinfo -F alias "$MODULE" | LC_ALL=C sort | cmp - "$ROOT/reference/original.alias"
    modinfo -F depends "$MODULE" | tr ',' '\n' | LC_ALL=C sort | cmp - "$ROOT/reference/original.depends"
    python3 "$ROOT/scripts/verify-signature.py" "$MODULE" "$CERT"
    # Restrict the initial experimental boot to the module defaults. No hidden
    # options or custom governor installation. GRUB manual edits are outside
    # script control and must also be avoided by the operator.
    if [[ "$experimental" == 1 ]]; then
        echo 'Experimental module: full hardware qualification pending.'
        modprobe -c > "$T/modprobe.conf"
        if grep -E '^[[:space:]]*options[[:space:]]+nouveau([[:space:]]|$)' "$T/modprobe.conf"; then
            die 'Custom Nouveau modprobe options detected. Review before an experimental boot.'
        fi
        if grep -E '(^|[[:space:]])nouveau\.' "$PROC/cmdline"; then
            die 'Nouveau boot options detected in the running kernel command line.'
        fi
        if [[ -r "$BOOT/grub/grub.cfg" ]] && grep -E '^[[:space:]]*linux(efi)?[[:space:]].*[[:space:]]nouveau\.' "$BOOT/grub/grub.cfg"; then
            die 'Nouveau boot options detected in GRUB. Review before experimental switching.'
        fi
        if command -v systemctl >/dev/null && { systemctl is-active --quiet nouveau-dynclockd.service || systemctl is-enabled --quiet nouveau-dynclockd.service; }; then
            die 'External Nouveau governor detected; stop and review.'
        fi
        echo 'Initial test only: no NvClkMode, manual P-state, LAB parameters or external governor.'
    fi
    rm -rf -- "$T"; T=''; trap - EXIT
    fallback=0
    for image in "$BOOT"/vmlinuz-*; do
        other="${image##*/vmlinuz-}"
        if [[ "$other" != "$REL" && -f "$image" && -f "$BOOT/initrd.img-$other" ]]; then
            echo "Alternative kernel/initramfs present: $other"
            fallback=1
        fi
    done
    [[ $fallback == 1 ]] || die 'No other kernel/initramfs pair found.'
fi
status
[[ "$MODE" == --apply ]] || { echo "Check complete for $VARIANT. No files modified."; exit 0; }
echo 'The active driver will not be unloaded. Keep a verified bootable GRUB fallback available.'
if [[ "$experimental" == 1 ]]; then
    echo 'Experimental first boot: acknowledge that the GPU may hang or fail to initialize; do not enable reclocking.'
fi
if [[ "$VARIANT" != original ]]; then
    echo 'Confirm that the alternate boot entry or Build004 with module_blacklist=nouveau has actually been boot-tested.'
fi
read -r -p "Type $VARIANT to change the next boot selection: " confirmation
[[ "$confirmation" == "$VARIANT" ]] || die 'Cancelled.'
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
    trap - EXIT INT TERM
    set +e
    if [[ -n "$temp_module" ]]; then rm -f -- "$temp_module"; fi
    if [[ "$changed" == 1 ]]; then
        echo "Switch failed; restoring prior module selection and initramfs." >&2
        failed=0
        if [[ -f "$BACKUP/previous-nouveau.ko" ]]; then
            restore_tmp="$(mktemp "$OVDIR/.restore-XXXXXX")" || failed=1
            if [[ -n "${restore_tmp:-}" ]]; then
                cp -p "$BACKUP/previous-nouveau.ko" "$restore_tmp" && mv -T "$restore_tmp" "$OVERRIDE" || failed=1
                rm -f -- "$restore_tmp"
            fi
        else
            rm -f -- "$OVERRIDE" || failed=1
        fi
        depmod -a "$REL" || failed=1
        tmp_initrd="$(mktemp "$BOOT/.gpuchef-initrd-XXXXXX")" || failed=1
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
if [[ "$VARIANT" != original ]]; then
    temp_module="$(mktemp "$OVDIR/.nouveau-XXXXXX")"
    install -m 0644 "$MODULE" "$temp_module"
    cmp "$MODULE" "$temp_module"
    # Re-verify the actual copy which will be installed.
    python3 "$ROOT/scripts/verify-signature.py" "$temp_module" "$CERT"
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
pattern="/lib/modules/$REL/"
before="$(grep -Ec "(/|^)lib/modules/$REL/.*/nouveau\.ko(\.(zst|xz|gz))?$" "$BACKUP/initramfs-before.list" || true)"
after="$(grep -E "(/|^)lib/modules/$REL/.*/nouveau\.ko(\.(zst|xz|gz))?$" "$BACKUP/initramfs-after.list" || true)"
if [[ -n "$after" ]]; then
    [[ "$(printf '%s\n' "$after" | wc -l)" -eq 1 ]] || die 'Multiple Nouveau modules in initramfs.'
    after="/$after"
    if [[ "$VARIANT" != original ]]; then
        [[ "$after" == *"$pattern"updates/gpuchef/nouveau.ko ]] || die 'Wrong Nouveau path in initramfs.'
    else
        [[ "$after" == *"$pattern"kernel/drivers/gpu/drm/nouveau/"$ORIGINAL_NAME" ]] || die 'Wrong original path in initramfs.'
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
