#!/usr/bin/env bash
set -euo pipefail
D="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/packages}"
[[ $# -le 1 && -d "$D" ]] || { echo 'Usage: verify-packages.sh [packages-directory]' >&2; exit 2; }
cd "$D"
[[ -f SHA256SUMS && ! -L SHA256SUMS ]] || { echo 'Missing or unsafe manifest' >&2; exit 1; }
declare -A SEEN=()
while read -r hash file extra; do
    [[ "$hash" =~ ^[0-9a-fA-F]{64}$ && "$file" =~ ^[a-zA-Z0-9][a-zA-Z0-9._+~-]*\.(deb|der)$ && -z "${extra:-}" ]] || { echo 'Unsafe manifest entry' >&2; exit 1; }
    [[ -z "${SEEN[$file]+x}" && -f "$file" && ! -L "$file" ]] || { echo "Duplicate or missing package: $file" >&2; exit 1; }
    SEEN[$file]=1
done < SHA256SUMS
shopt -s nullglob
files=(*.deb *.der)
[[ ${#files[@]} -gt 1 && ${#files[@]} == ${#SEEN[@]} ]] || { echo 'Manifest does not cover all packages' >&2; exit 1; }
for f in "${files[@]}"; do [[ -n "${SEEN[$f]+x}" ]] || exit 1; done
sha256sum --strict -c SHA256SUMS
