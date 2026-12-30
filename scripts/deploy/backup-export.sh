#!/usr/bin/env bash
# GPUChef: export the entire laptop project to an external filesystem.
# Usage: ./scripts/backup-export.sh /path/to/mounted/USB
set -euo pipefail
umask 077

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
[[ $# -eq 1 && -d "$1" ]] || {
    echo "Usage: $0 /path/to/mounted/USB" >&2; exit 2;
}
DEST="$(realpath -e -- "$1")"
[[ -w "$DEST" ]] || { echo "Destination is not writable." >&2; exit 2; }
case "$DEST/" in
    "$ROOT/"*) echo "Refusing to archive inside the source project." >&2; exit 2 ;;
esac
[[ "$(stat -c %d "$ROOT")" != "$(stat -c %d "$DEST")" ]] || {
    echo "Refusing destination on the same filesystem as the project." >&2; exit 2;
}

echo "Source: $ROOT"
echo "Destination: $DEST"
findmnt -T "$DEST"
du -sh "$ROOT"
df -h "$DEST"
echo "This archive may contain private logs and configuration. Do not publish it."
read -r -p "Is this the intended external storage? Type yes: " CONFIRM
[[ "$CONFIRM" == yes ]] || { echo "Cancelled."; exit 1; }

# Conservative free-space precheck (compression is not assumed).
NEEDED="$(du -sb "$ROOT" | awk '{print $1}')"
AVAILABLE="$(df -PB1 "$DEST" | awk 'NR==2 {print $4}')"
[[ "$AVAILABLE" =~ ^[0-9]+$ && "$AVAILABLE" -gt "$((NEEDED + 16777216))" ]] || {
    echo "Not enough space for an uncompressed-sized backup." >&2; exit 2;
}
FSTYPE="$(findmnt -n -o FSTYPE -T "$DEST")"
if [[ "$FSTYPE" == vfat || "$FSTYPE" == msdos || "$FSTYPE" == fat ]]; then
    [[ "$NEEDED" -lt 4200000000 ]] || {
        echo "FAT32 single-file limit: use an exFAT/ext4 destination." >&2; exit 2;
    }
fi

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="$(mktemp -d "$DEST/gpuchef-backup-$STAMP-XXXXXX")"
ARCHIVE="gpuchef-$STAMP.tar.gz"
touch "$OUT/INCOMPLETE"
echo "Writing archive (all project files, including benchmarks and packages)..."
# No deletion of source files. A failed transfer remains marked incomplete.
tar -C "$(dirname -- "$ROOT")" -czf "$OUT/$ARCHIVE.partial" -- "$(basename -- "$ROOT")"
mv -- "$OUT/$ARCHIVE.partial" "$OUT/$ARCHIVE"
(
    cd -- "$OUT"
    sha256sum -- "$ARCHIVE" > SHA256SUMS
    sha256sum -c SHA256SUMS
    tar -tzf "$ARCHIVE" > archive-contents.txt
)
sync
rm -- "$OUT/INCOMPLETE"
sync
echo "Verified backup: $OUT"
echo "Copy the complete folder to the development PC and run sha256sum -c SHA256SUMS there."
echo "This is a GPUChef project backup, not a full backup of /home or a disk image."
