#!/usr/bin/env bash
# Export one existing, non-merge commit without modifying the source worktree.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'HELP'
Usage:
  scripts/export-patch.sh kernel  COMMIT 0002-short-description [--repo PATH]
  scripts/export-patch.sh nouveau COMMIT 0001-short-description [--repo PATH] [--driver-tree]

Default source repository: gpuchef-kernel-test-7.0.0-61/
--repo PATH: another local Git repository with a kernel-root layout.
--driver-tree: Nouveau-only Git repository whose root is the original driver
               directory (requires --repo). Paths are normalized to kernel root.

COMMIT must be a single existing commit with one available parent.
Writes only patches/<area>/<name>.patch; never overwrites an existing number.
No commits, builds, fetches, signing, or patch application to a real worktree.
HELP
}
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage; exit 0; fi
[[ $# -ge 3 ]] || { usage >&2; exit 2; }
AREA=$1; REV=$2; NAME=$3; shift 3
[[ "$AREA" == kernel || "$AREA" == nouveau ]] || die 'Area must be kernel or nouveau.'
[[ "$NAME" =~ ^[0-9]{4}-[a-z0-9]+(-[a-z0-9]+)*$ ]] || die 'Choose a name like 0002-ahci-diagnostics (no .patch extension).'
[[ "${NAME:0:4}" != 0000 ]] || die 'Use a patch number starting at 0001.'
REPO="$ROOT/gpuchef-kernel-test-7.0.0-61"
EXPLICIT_REPO=0
DRIVER_TREE=0
while (( $# )); do
    case "$1" in
        --repo)
            [[ $# -ge 2 && $EXPLICIT_REPO == 0 ]] || die '--repo needs one path.'
            REPO=$2; EXPLICIT_REPO=1; shift 2 ;;
        --driver-tree)
            [[ $DRIVER_TREE == 0 ]] || die 'Duplicate --driver-tree.'
            DRIVER_TREE=1; shift ;;
        *) die "Unknown option: $1" ;;
    esac
done
if (( DRIVER_TREE )); then
    [[ "$AREA" == nouveau && $EXPLICIT_REPO == 1 ]] || die '--driver-tree requires nouveau and an explicit --repo.'
fi
[[ -d "$REPO" ]] || die "Repository missing: $REPO"
REPO="$(cd -- "$REPO" && pwd -P)"
TOP="$(git -C "$REPO" rev-parse --show-toplevel)" || die 'Not a Git worktree.'
[[ "$(cd -- "$TOP" && pwd -P)" == "$REPO" ]] || die 'Pass the root of the source Git repository, not a subdirectory.'
SHA="$(git -C "$REPO" rev-parse --verify --end-of-options "$REV^{commit}")" || die 'Commit not found.'
read -r -a PARENTS <<< "$(git -C "$REPO" rev-list --parents -n 1 "$SHA")"
[[ ${#PARENTS[@]} == 2 ]] || die 'Root, merge, or shallow-boundary commits are not supported. Select one ordinary commit with an available parent.'
PARENT="${PARENTS[1]}"
git -C "$REPO" cat-file -e "$PARENT^{commit}" || die 'Parent commit not available.'

# Check repository layout at the selected commit, rather than assuming a path.
if (( DRIVER_TREE )); then
    [[ "$(git -C "$REPO" cat-file -t "$SHA:nvkm" 2>/dev/null || true)" == tree ]] ||
        die 'Driver-only repo must have nvkm/ at its root.'
    if ! git -C "$REPO" cat-file -e "$SHA:Kbuild" 2>/dev/null &&
       ! git -C "$REPO" cat-file -e "$SHA:Makefile" 2>/dev/null; then
        die 'Driver-only repo is missing Kbuild/Makefile.'
    fi
    PREFIX='drivers/gpu/drm/nouveau/'
    STRIP=5   # a/drivers/gpu/drm/nouveau/ when testing against driver-only repo
else
    [[ "$(git -C "$REPO" cat-file -t "$SHA:drivers/gpu/drm/nouveau" 2>/dev/null || true)" == tree ]] ||
        die 'Expected a Linux kernel-root repository containing drivers/gpu/drm/nouveau/.'
    git -C "$REPO" cat-file -e "$SHA:Makefile" 2>/dev/null || die 'Kernel Makefile missing.'
    PREFIX=''
    STRIP=1
fi

OUT="$ROOT/patches/$AREA"
mkdir -p -- "$OUT"
[[ ! -L "$ROOT/patches" && ! -L "$OUT" ]] || die 'Patch output directory must not be a symlink.'
shopt -s nullglob
existing=( "$OUT/${NAME:0:4}-"*.patch )
(( ${#existing[@]} == 0 )) || die "Patch number ${NAME:0:4} already exists in $OUT."
DEST="$OUT/$NAME.patch"
TMP="$(mktemp -d -- "$OUT/.export-XXXXXX")"
trap 'rm -rf -- "$TMP"' EXIT

# Check the complete commit, including deletions, with NUL-delimited paths.
git -C "$REPO" diff-tree --no-commit-id --name-only -r --no-renames -z "$PARENT" "$SHA" > "$TMP/paths"
[[ -s "$TMP/paths" ]] || die 'The selected commit has no file changes.'
while IFS= read -r -d '' p; do
    if (( ! DRIVER_TREE )); then
        case "$AREA:$p" in
            kernel:drivers/gpu/drm/nouveau/*)
                die "Kernel commit includes Nouveau: $p. Export separate commits by area." ;;
            nouveau:drivers/gpu/drm/nouveau/*) ;;
            nouveau:*) die "Nouveau commit includes another kernel subsystem: $p. Split or review separately." ;;
        esac
    fi
    case "$p" in
        *.key|*.pem|*.p12|*.pfx|*.deb|*.ko|*.ko.zst|*.o|*.log|*/.env|.env)
            die "Potential secret or generated file in commit: $p. Review the commit before exporting." ;;
    esac
done < "$TMP/paths"

git -C "$REPO" -c color.ui=false -c core.quotePath=true format-patch \
    --stdout -1 --full-index --binary --no-renames --no-signature --no-cover-letter \
    --no-numbered --no-thread --no-ext-diff \
    "--src-prefix=a/$PREFIX" "--dst-prefix=b/$PREFIX" "$SHA" > "$TMP/output.patch"
[[ -s "$TMP/output.patch" ]] || die 'No patch produced.'
if grep -IqE '^[+ -]-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY-----' "$TMP/output.patch"; then
    die 'Private-key marker detected in patch; do not publish.'
fi

# Check exact parent using an isolated temporary index. No real index/worktree changes.
GIT_INDEX_FILE="$TMP/parent.index" git -C "$REPO" read-tree "$PARENT"
GIT_INDEX_FILE="$TMP/parent.index" git -C "$REPO" apply --cached --check "-p$STRIP" "$TMP/output.patch"
chmod 0644 "$TMP/output.patch"
# Atomic create, cannot overwrite an existing destination.
ln -T -- "$TMP/output.patch" "$DEST" || die "Could not create $DEST without replacing it."
printf 'Source: %s\nParent: %s\nCommit: %s\n' "$REPO" "$PARENT" "$SHA"
printf 'Patch created: %s\n' "$DEST"
printf 'Checked against the exact parent in a temporary Git index.\n'
printf 'Review before publication; only committed changes are exported.\n'
printf 'No real source files, commits, build artifacts or signings were changed.\n'
