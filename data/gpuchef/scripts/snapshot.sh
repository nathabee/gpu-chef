#!/usr/bin/env bash
# GPUChef: read-only system inventory for reproducible HDD/SSD comparisons.
# Usage: ./scripts/snapshot.sh hdd dvd-removed [disk]
set -euo pipefail
umask 077

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
MEDIUM="${1:-}"
CONFIG="${2:-dvd-removed}"
DISK="${3:-}"

usage() { echo "Usage: $0 {hdd|ssd} [configuration] [/dev/disk]" >&2; }
[[ "$MEDIUM" == hdd || "$MEDIUM" == ssd ]] || { usage; exit 2; }
[[ "$CONFIG" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ ]] || { usage; exit 2; }
[[ $# -le 3 ]] || { usage; exit 2; }

if [[ -z "$DISK" ]]; then
    SRC="$(findmnt -n -o SOURCE /)"
    SRC="${SRC%%\[*}"
    PARENT="$(lsblk -ndo PKNAME "$SRC")"
    DISK="${PARENT:+/dev/$PARENT}"
    [[ -n "$DISK" ]] || DISK="$SRC"
fi
DISK="$(realpath -e -- "$DISK")"
[[ -b "$DISK" && "$(lsblk -ndo TYPE "$DISK")" == disk ]] || {
    echo "Cannot identify a single physical disk; specify it explicitly." >&2; exit 2;
}

sudo -v
PARENT="$ROOT/backups/snapshots/$MEDIUM/$CONFIG"
mkdir -p -- "$PARENT"
OUT="$(mktemp -d "$PARENT/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")"
STATUS="$OUT/status.tsv"
printf 'file\texit_status\n' > "$STATUS"
FAILED=0

capture() {
    local file="$1" rc
    shift
    printf 'Collecting %s\n' "$file"
    if "$@" > "$OUT/$file" 2>&1; then
        rc=0
    else
        rc=$?
        FAILED=$((FAILED + 1))
        printf '  Warning: exit %s (details in %s)\n' "$rc" "$file" >&2
    fi
    printf '%s\t%s\n' "$file" "$rc" >> "$STATUS"
}

{
    printf 'date_local=%s\ndate_utc=%s\n' "$(date -Is)" "$(date -u -Is)"
    printf 'medium=%s\nconfiguration=%s\ndisk=%s\n' "$MEDIUM" "$CONFIG" "$DISK"
    printf 'boot_id=%s\n' "$(cat /proc/sys/kernel/random/boot_id)"
    printf 'kernel=%s\n' "$(uname -r)"
} > "$OUT/metadata.txt"
capture os-release.txt cat /etc/os-release
capture uname.txt uname -a
capture kernel-command-line.txt cat /proc/cmdline
capture cpu.txt lscpu
capture memory.txt free -h
capture pci.txt lspci -nnk
capture pci-ahci.txt sudo lspci -nnvv -s 00:1f.2
capture pci-nvidia.txt sudo lspci -nnvv -s 09:00.0
capture storage.txt lsblk -o NAME,TYPE,SIZE,FSTYPE,UUID,PARTUUID,MOUNTPOINTS,MODEL,ROTA,TRAN
capture mounts.txt findmnt
capture partition-table.txt sudo sfdisk --dump "$DISK"
capture grub.conf cat /etc/default/grub
capture fstab cat /etc/fstab
capture kernel.config cat "/boot/config-$(uname -r)"
capture boot-files.txt ls -lh /boot
capture modules.txt lsmod
capture nouveau-module.txt modinfo -k "$(uname -r)" nouveau
capture ahci-module.txt modinfo -k "$(uname -r)" ahci
capture modprobe-config.txt modprobe -c
capture installed-packages.tsv dpkg-query -W -f='${Package}\t${Version}\n'
capture manual-packages.txt apt-mark showmanual
capture apt-policy.txt apt-cache policy
capture secure-boot.txt mokutil --sb-state
capture efi-boot.txt sudo efibootmgr -v
capture boot-history.txt sudo journalctl --list-boots --no-pager
capture kernel-all-boots.log sudo journalctl _TRANSPORT=kernel --no-pager
capture current-boot-errors.log sudo journalctl -b -p err --no-pager
capture previous-boot-tail.log bash -o pipefail -c 'sudo journalctl -b -1 --no-pager | tail -100'
capture boot-time.txt systemd-analyze time
capture boot-blame.txt systemd-analyze blame
capture boot-critical-chain.txt systemd-analyze critical-chain

if command -v snap >/dev/null; then capture snap-packages.txt snap list; fi
if command -v smartctl >/dev/null; then capture disk-smart.txt sudo smartctl -a "$DISK"; fi
if command -v hdparm >/dev/null; then capture disk-apm.txt sudo hdparm -B "$DISK"; fi
if command -v inxi >/dev/null; then capture graphics.txt inxi -G; fi
if command -v glxinfo >/dev/null && [[ -n "${DISPLAY:-}" ]]; then
    capture glxinfo-default.txt glxinfo -B
fi
if command -v cpupower >/dev/null; then capture cpu-frequency.txt cpupower frequency-info; fi
if command -v perf >/dev/null; then capture perf-version.txt perf --version; fi
if command -v glmark2 >/dev/null; then capture glmark2-version.txt glmark2 --version; fi

capture sata-registers.txt bash -e -c '
    echo "PCS 92.w"
    sudo setpci -s 0000:00:1f.2 92.w
    echo "SCLKGC 94.l"
    sudo setpci -s 0000:00:1f.2 94.l
    echo "SCLKGC2 98.l"
    sudo setpci -s 0000:00:1f.2 98.l
'
capture sata-parameters.txt bash -c '
    shopt -s nullglob
    for f in /sys/module/ahci/parameters/* /sys/module/libahci/parameters/* /sys/class/ata_device/*/class /sys/class/ata_link/*/sata_spd; do
        sudo grep -H . "$f" || true
    done
'
capture sata-dynamic-debug.txt bash -o pipefail -c "sudo grep -E 'drivers/ata/(ahci|libahci)\\.c:' /proc/dynamic_debug/control"
capture cdrom.txt cat /proc/sys/dev/cdrom/info

CERT="$ROOT/packages/build004-signed/gpuchef-boot.cert.der"
if [[ -f "$CERT" ]]; then
    capture gpuchef-certificate.txt openssl x509 -inform DER -in "$CERT" -noout -subject -dates -fingerprint -sha256
    capture gpuchef-mok.txt sudo mokutil --test-key "$CERT"
fi
# Copy modprobe configuration, not private account data or private keys.
if ! cp -a /etc/modprobe.d "$OUT/"; then
    FAILED=$((FAILED + 1))
    printf 'modprobe.d\t1\n' >> "$STATUS"
fi

# Preserve only a diagnostic excerpt from the crash report, never its core dump.
CRASH="/var/crash/_usr_bin_xfdesktop.$(id -u).crash"
if [[ -f "$CRASH" ]]; then
    capture xfdesktop-crash-summary.txt sudo grep -aE '^(ProblemType|Date|ExecutablePath|Package|Signal|Title|KernelVersion):' "$CRASH"
    capture xfdesktop-stacktrace.txt sudo grep -a -A 25 '^Stacktrace:' "$CRASH"
fi

printf '\nSnapshot: %s\nWarnings: %s (see status.tsv; optional commands may be unavailable)\n' "$OUT" "$FAILED"
