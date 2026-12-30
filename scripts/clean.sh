#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/reference.sh"
check_kernel
echo "Kernel directory: $KERNEL_ROOT"
if [[ -d "$KERNEL_ROOT/debian/build" ]]; then du -sh "$KERNEL_ROOT/debian/build"; fi
echo 'Automatic cleaning is deliberately disabled to preserve Build004.'
echo "For a fresh clone run prepare.sh --init in the new project directory; never clean Build004 automatically."
echo 'The historical cleaning command was fakeroot debian/rules clean do_lmm=true do_linux_main_modules_depends=false.'
