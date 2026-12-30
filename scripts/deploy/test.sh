#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$ROOT/logs"
LOG="$(mktemp "$ROOT/logs/system-$(date +%Y%m%d-%H%M%S)-XXXXXX.log")"
{
    date -Is
    uname -r
    cat /proc/cmdline
    echo 'Kernel taint:'
    cat /proc/sys/kernel/tainted
    mokutil --sb-state || true
    lsmod | grep -E '^(i915|nouveau)[[:space:]]' || true
    lspci -nnk -s 09:00.0 || true
    lsblk -d -o NAME,MODEL,SIZE,ROTA,TRAN
    systemd-analyze time || true
    echo 'For full kernel log: sudo journalctl -b -k --no-pager'
    if command -v glxinfo >/dev/null && [[ -n "${DISPLAY:-}" ]]; then
        glxinfo -B || true
        DRI_PRIME=pci-0000_09_00_0 glxinfo -B || true
    fi
} 2>&1 | tee "$LOG"
echo "Log: $LOG"
