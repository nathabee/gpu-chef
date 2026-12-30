#!/usr/bin/env bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || exit 1

KERNEL_ROOT="${KERNEL_ROOT:-$PROJECT_ROOT/gpuchef-kernel-test-7.0.0-61}"

cd "$KERNEL_ROOT" || exit 1


CHANGELOG="debian.hwe-7.0/changelog"

VERSION=$(dpkg-parsechangelog -l "$CHANGELOG" -S Version)

echo "GPUChef Kernel Preparation"
echo "Current version: $VERSION"
echo "Git branch: $(git branch --show-current)"

# Read-only verification
if [[ "${1:-}" == "--check" ]]; then
    head -n 1 "$CHANGELOG"

    if [[ -f debian/control ]]; then
        dpkg-checkbuilddeps
        echo "Build dependencies: OK"
    fi

    exit 0
fi

ABI="${1:-999}"

if [[ ! "$ABI" =~ ^[0-9]+$ ]]; then
    echo "Error: ABI must be numeric."
    exit 1
fi

# Protect existing build files
if [[ -d debian/build || -d debian/stamps ]]; then
    echo "Error: Existing build files detected."
    echo "Preparation could delete compiled files."
    echo "Use --check or clean the build explicitly."
    exit 1
fi

# Set experimental ABI
sed -E -i \
    "1s/(\([0-9]+\.[0-9]+\.[0-9]+-)[0-9]+(\.)/\1${ABI}\2/" \
    "$CHANGELOG"

echo "New version:"
head -n 1 "$CHANGELOG"

# Prepare Ubuntu packaging
fakeroot debian/rules clean \
    do_lmm=true \
    do_linux_main_modules_depends=false

# Verify dependencies
dpkg-checkbuilddeps

echo "Preparation completed successfully."
