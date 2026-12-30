#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEST="$ROOT/nouveau/upstream/nouveau-fix"
URL=https://github.com/xnderv/nouveau-fix.git
if [[ "${1:---check}" == --check ]]; then
    if [[ -d "$DEST/.git" ]]; then git -C "$DEST" rev-parse HEAD; else echo "Not cloned yet: $DEST"; fi
    exit 0
fi
[[ $# == 1 && "$1" =~ ^[0-9a-fA-F]{40}$ && ! -e "$DEST" ]] || { echo 'Usage: clone-upstream.sh EXACT_REVIEWED_COMMIT_SHA (target must not exist)'; exit 2; }
mkdir -p "$(dirname "$DEST")"
git init "$DEST"
git -C "$DEST" remote add origin "$URL"
git -C "$DEST" fetch --no-tags --depth=1 origin "$1"
[[ "$(git -C "$DEST" rev-parse FETCH_HEAD)" == "$1" ]] || exit 1
git -C "$DEST" checkout --detach FETCH_HEAD
echo 'Only source was downloaded; no external build or install script executed.'
