#!/usr/bin/env bash
set -euo pipefail
echo "Current kernel: $(uname -r)"
echo 'Available kernel images with initrd:'
shopt -s nullglob
for f in /boot/vmlinuz-*; do
    v="${f##*/vmlinuz-}"
    [[ -f "/boot/initrd.img-$v" ]] && printf '  %s\n' "$v"
done
cat <<'TEXT'
Safe rollback (no package deletion):
1. Reboot and open GRUB (Esc if menu hidden).
2. Select Advanced options for Ubuntu.
3. Select the previously working kernel. Prefer Build004 if a newer experiment failed.
4. Verify uname -r, graphics and shutdown before changing defaults or removing anything.
This script intentionally does not remove packages or automatically reboot.
TEXT
