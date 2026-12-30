#!/usr/bin/env bash

set -o pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || exit 1

KERNEL_ROOT="${KERNEL_ROOT:-$PROJECT_ROOT/gpuchef-kernel-test-7.0.0-61}"

cd "$KERNEL_ROOT" || exit 1

JOBS="${JOBS:-$(nproc)}"

TIMESTAMP=$(date +%Y-%m-%d_%H-%M-%S)

mkdir -p "$PROJECT_ROOT/logs"

LOG="$PROJECT_ROOT/logs/gpuchef-build-${TIMESTAMP}.log"

echo "GPUChef Kernel Build"
echo "Project root: $PROJECT_ROOT"
echo "Kernel root: $KERNEL_ROOT"
echo "Parallel jobs: $JOBS"

{
    time DEB_BUILD_OPTIONS="parallel=$JOBS" \
        fakeroot debian/rules binary \
        do_lmm=true \
        do_linux_main_modules_depends=false

} 2>&1 | tee "$LOG"

STATUS=$?

echo "Build exit status: $STATUS" | tee -a "$LOG"

exit "$STATUS"
