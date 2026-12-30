#!/usr/bin/env bash
# GPUChef: file-based sequential and 4 KiB random storage benchmark.
# Usage: ./scripts/benchmark-storage.sh hdd dvd-removed
set -euo pipefail
umask 077

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
MEDIUM="${1:-}"
CONFIG="${2:-dvd-removed}"
[[ "$MEDIUM" == hdd || "$MEDIUM" == ssd ]] || {
    echo "Usage: $0 {hdd|ssd} [configuration]" >&2; exit 2;
}
[[ "$CONFIG" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ && $# -le 2 ]] || exit 2
[[ "$EUID" -ne 0 ]] || { echo "Run this as your normal user, not root." >&2; exit 2; }
command -v fio >/dev/null || { echo "Missing fio: sudo apt install fio" >&2; exit 2; }
FIO_VERSION="$(fio --version)"
[[ "$FIO_VERSION" =~ ^fio-[0-9] ]] || { echo "Not the Flexible I/O Tester: $FIO_VERSION" >&2; exit 2; }
command -v python3 >/dev/null || { echo "Missing python3." >&2; exit 2; }

# Verify the hdd/ssd label when Linux can identify a single backing disk.
SRC="$(findmnt -n -o SOURCE -T "$ROOT")"
SRC="${SRC%%\[*}"
if [[ -b "$SRC" ]]; then
    PARENT_DISK="$(lsblk -ndo PKNAME "$SRC")"
    PHYSICAL="${PARENT_DISK:+/dev/$PARENT_DISK}"
    PHYSICAL="${PHYSICAL:-$SRC}"
    if [[ "$(lsblk -ndo TYPE "$PHYSICAL")" == disk ]]; then
        ROTA="$(lsblk -ndo ROTA "$PHYSICAL")"
        if [[ "$MEDIUM:$ROTA" == hdd:0 || "$MEDIUM:$ROTA" == ssd:1 ]]; then
            echo "Storage label $MEDIUM conflicts with ROTA=$ROTA on $PHYSICAL." >&2
            exit 2
        fi
    fi
fi

# Test only the project filesystem; never write to a block device.
AVAILABLE="$(df -PB1 "$ROOT" | awk 'NR==2 {print $4}')"
[[ "$AVAILABLE" =~ ^[0-9]+$ && "$AVAILABLE" -ge 3221225472 ]] || {
    echo "At least 3 GiB free space required." >&2; exit 2;
}
PARENT="$ROOT/benchmarks/$MEDIUM/$CONFIG/storage"
mkdir -p -- "$PARENT"
OUT="$(mktemp -d "$PARENT/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")"
TESTDIR="$(mktemp -d "$ROOT/.storage-test-XXXXXX")"
TESTFILE="$TESTDIR/fio-test.bin"
cleanup() {
    rm -f -- "$TESTFILE"
    rmdir -- "$TESTDIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
touch "$OUT/INCOMPLETE"

{
    date -Is
    echo "Kernel: $(uname -r)"
    echo "Boot ID: $(cat /proc/sys/kernel/random/boot_id)"
    echo "Storage: $MEDIUM"
    echo "Configuration: $CONFIG"
    echo "Fio: $FIO_VERSION"
    echo "Test size: 1 GiB, direct I/O, one job, QD1"
    echo "Random tests: 30 seconds each"
    echo "Sequential tests: full 1 GiB"
    cat /proc/cmdline
    findmnt -T "$ROOT"
    lsblk -o NAME,TYPE,MODEL,SIZE,ROTA,TRAN,MOUNTPOINTS
    df -h "$ROOT"
} > "$OUT/metadata.txt" 2>&1

echo "Test filesystem:"
findmnt -T "$ROOT"
echo "Confirm this is the intended $MEDIUM drive."
echo "Temporary test file: $TESTFILE"
echo "Results: $OUT"
echo "Keep laptop on AC power and close other applications."
echo "No raw device writes; 1 GiB temporary file will be removed."

COMMON=(--filename="$TESTFILE" --size=1G --ioengine=psync
    --direct=1 --iodepth=1 --numjobs=1 --group_reporting
    --eta=never --output-format=json --randrepeat=1)

run_fio() {
    local name="$1"
    shift
    echo "=== $name ==="
    if ! fio --name="$name" "${COMMON[@]}" "$@" \
        --output="$OUT/$name.json" 2> "$OUT/$name.stderr.log"; then
        echo "fio failed; see $OUT/$name.stderr.log" >&2
        cat "$OUT/$name.stderr.log" >&2
        exit 1
    fi
}

# Populate the whole test file before measuring reads.
run_fio sequential-write --rw=write --bs=1M --end_fsync=1
run_fio sequential-read --rw=read --bs=1M --allow_file_create=0 --readonly
run_fio random-read-4k --rw=randread --bs=4k --time_based --runtime=30 --allow_file_create=0 --readonly
run_fio random-write-4k --rw=randwrite --bs=4k --time_based --runtime=30 --allow_file_create=0 --end_fsync=1

python3 - "$OUT" <<'PY' | tee "$OUT/summary.tsv"
import json
import sys
from pathlib import Path
root = Path(sys.argv[1])
print("test\tMiB/s\tIOPS\tmean_clat_ms\tp99_clat_ms\truntime_ms")
for name, direction in [
    ("sequential-write", "write"), ("sequential-read", "read"),
    ("random-read-4k", "read"), ("random-write-4k", "write"),
]:
    job = json.loads((root / (name + ".json")).read_text())["jobs"][0]
    if job.get("error", 0):
        raise SystemExit(f"fio job error: {name}: {job['error']}")
    d = job[direction]
    clat = d.get("clat_ns", {})
    mean = clat.get("mean")
    p99 = next((v for k, v in clat.get("percentile", {}).items()
                if float(k) == 99.0), None)
    fmt = lambda x: "NA" if x is None else f"{x / 1e6:.4f}"
    bw = d.get("bw_bytes", d.get("bw", 0) * 1024) / 1048576
    print(f"{name}\t{bw:.2f}\t{d['iops']:.2f}\t{fmt(mean)}\t{fmt(p99)}\t{d['runtime']}")
PY

rm -- "$OUT/INCOMPLETE"
echo "Storage benchmark complete: $OUT"
