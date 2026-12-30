#!/usr/bin/env bash
# Build004 source reference, verified against the developer's local Git output.
PROJECT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
UPSTREAM_ROOT="$PROJECT_ROOT/ubuntu-kernel-noble-hwe-7.0"
KERNEL_ROOT="${KERNEL_ROOT:-$PROJECT_ROOT/gpuchef-kernel-test-7.0.0-61}"
UPSTREAM_URL='https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/noble'
UPSTREAM_REF='hwe-7.0-next--2026.12.28-1--auto'
BASE_COMMIT='020e2c62f036ac8a9493fd42a194d1b9ae5a8155'
BUILD004_COMMIT='51512a652ba2030254811cb1a5467cce265b1a5d'
KERNEL_BRANCH='gpuchef-test-7.0.0-61'
REFERENCE_VERSION='7.0.0-999.61~24.04.1'
REFERENCE_RELEASE='7.0.0-999-generic'
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
as_user() { [[ $EUID -ne 0 ]] || die 'Run as a normal user.'; }
build_id() { [[ "$1" =~ ^build[0-9][0-9][0-9]+$ ]] || die 'Use a build ID such as build005.'; }
check_kernel() {
    [[ -d "$KERNEL_ROOT/debian.hwe-7.0" ]] || die "Missing kernel tree: $KERNEL_ROOT. See prepare.sh --init."
    git -C "$KERNEL_ROOT" rev-parse --show-toplevel >/dev/null || die 'Invalid kernel worktree.'
    [[ "$(git -C "$KERNEL_ROOT" rev-parse --show-toplevel)" == "$(realpath "$KERNEL_ROOT")" ]] || die 'Not the kernel repository.'
}
kernel_version() { dpkg-parsechangelog -l "$KERNEL_ROOT/debian.hwe-7.0/changelog" -S Version; }
package_flags=(do_lmm=true do_linux_main_modules_depends=false)
