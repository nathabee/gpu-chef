#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/reference.sh"
BUILD="${1:-build004}"
build_id "$BUILD"
while IFS= read -r -d '' f; do bash -n "$f"; done < <(find "$PROJECT_ROOT/scripts" "$PROJECT_ROOT/nouveau/scripts" -name '*.sh' -type f -print0)
echo 'All shell scripts pass bash -n.'
bash "$PROJECT_ROOT/scripts/deploy.sh" --check "$BUILD"
echo 'Development-side test completed; no kernel installed.'
