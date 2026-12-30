
#!/usr/bin/env bash

set -euo pipefail

# GPUChef benchmark configuration
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

TEST="${1:-boot}"
STORAGE="${2:-hdd}"
CONFIG="${3:-dvd-removed}"

case "$STORAGE" in
    hdd|ssd) ;;
    *)
        echo "Error: Storage must be hdd or ssd."
        exit 1
        ;;
esac

if [[ ! "$CONFIG" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "Error: Invalid configuration name."
    exit 1
fi

OUTPUT="$PROJECT_ROOT/benchmarks/$STORAGE/$CONFIG"
TIMESTAMP=$(date +%Y-%m-%d_%H-%M-%S)

mkdir -p "$OUTPUT"

print_metadata() {
    echo "=========================================="
    echo "GPUChef Benchmark"
    echo "=========================================="
    echo "Date: $(date -Is)"
    echo "Kernel: $(uname -r)"
    echo "Storage: $STORAGE"
    echo "Configuration: $CONFIG"
    echo "Boot ID: $(cat /proc/sys/kernel/random/boot_id)"

    echo
    echo "=== Kernel parameters ==="
    cat /proc/cmdline
    echo
    echo "=== GRUB configuration ==="
    grep -E '^GRUB_(DEFAULT|TIMEOUT|TIMEOUT_STYLE)=' \
        /etc/default/grub
    echo
    echo "=== Storage devices ==="
    lsblk -d -o NAME,MODEL,SIZE,ROTA,TRAN

    echo
    echo "=== Graphics drivers ==="
    lsmod | grep -E '^(nouveau|i915)[[:space:]]' || true

    echo
    echo "=== Memory ==="
    free -h
}

case "$TEST" in

    boot)
        {
            print_metadata

            echo
            echo "=== Boot time ==="
            systemd-analyze time

            echo
            echo "=== Slowest services ==="
            systemd-analyze blame --no-pager | sed -n '1,20p'

            echo
            echo "=== Critical chain ==="
            systemd-analyze critical-chain graphical.target

        } 2>&1 | tee "$OUTPUT/boot-$TIMESTAMP.log"
        ;;

    gpu-intel)
        {
            print_metadata

            echo
            echo "=== Intel HD Graphics 4400 ==="

            DRI_PRIME=pci-0000_00_02_0 glxinfo -B

            DRI_PRIME=pci-0000_00_02_0 \
                glmark2 --off-screen --size 1280x720

        } 2>&1 | tee "$OUTPUT/intel-$TIMESTAMP.log"
        ;;

    gpu-nvidia)
        {
            print_metadata

            echo
            echo "=== NVIDIA GeForce 820M ==="

            DRI_PRIME=pci-0000_09_00_0 glxinfo -B

            DRI_PRIME=pci-0000_09_00_0 \
                glmark2 --off-screen --size 1280x720

        } 2>&1 | tee "$OUTPUT/nvidia-$TIMESTAMP.log"
        ;;

    *)
        echo "Usage:"
        echo "  $0 {boot|gpu-intel|gpu-nvidia} {hdd|ssd} CONFIG"
        exit 1
        ;;
esac

echo
echo "Benchmark completed."
echo "Results: $OUTPUT"
