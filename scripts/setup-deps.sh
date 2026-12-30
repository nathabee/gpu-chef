#!/usr/bin/env bash
set -euo pipefail
MODE="${1:---check}"
[[ $# -le 1 && ( "$MODE" == --check || "$MODE" == --apply ) ]] || { echo 'Usage: setup-deps.sh [--check|--apply]'; exit 2; }
packages=(fakeroot llvm libncurses-dev dwarves sbsigntool openssl git)
apt-get -s build-dep linux-hwe-7.0
apt-get -s install "${packages[@]}"
[[ "$MODE" == --apply ]] || { echo 'Simulation only. Enable matching Ubuntu deb-src if needed.'; exit 0; }
sudo apt-get build-dep linux-hwe-7.0
sudo apt-get install "${packages[@]}"
