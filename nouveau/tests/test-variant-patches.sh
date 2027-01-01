#!/usr/bin/env bash
# Synthetic tests: no network or kernel build, no real repository modifications.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/nouveau/scripts/lib" "$T/nouveau/config" "$T/scripts/lib" "$T/fixture"
cp "$HERE/scripts/lib/variant-common.sh" "$T/nouveau/scripts/lib/"
cp "$HERE/config/variants.conf" "$T/nouveau/config/"
cat > "$T/scripts/lib/reference.sh" <<'STUB'
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KERNEL_ROOT="$PROJECT_ROOT/unused"
REFERENCE_RELEASE=7.0.0-999-generic
die() { echo "Error: $*" >&2; exit 1; }
STUB
source "$T/nouveau/scripts/lib/variant-common.sh"
choose_variant nouveau-fix
[[ "$ID" == N002-nouveau-fix ]]
choose_variant nouveau-dkms
[[ "$ID" == N003-nouveau-dkms ]]
mkdir -p "$SRC/$DRIVER"
printf 'old\n' > "$SRC/$DRIVER/test.c"
git init -q "$SRC"
local_git add .
commit_source baseline
printf 'status\tpath\n' > "$WORK/series.tsv"
cat > "$T/change.patch" <<'PATCH'
diff -ruN a/test.c b/test.c
--- a/test.c
+++ b/test.c
@@ -1 +1 @@
-old
+new
PATCH
apply_one "$T/change.patch" driver no change.patch
[[ "$(cat "$SRC/$DRIVER/test.c")" == new ]]
apply_one "$T/change.patch" driver yes change.patch
grep -q 'already-present' "$WORK/series.tsv"
# A forward-only lab patch is not permitted to be silently skipped.
if (apply_one "$T/change.patch" driver no change.patch); then
    echo 'FAIL: duplicate lab patch accepted'; exit 1
fi
# A context mismatch in both directions is a hard failure.
sed 's/-old/-absent/; s/+new/+other/' "$T/change.patch" > "$T/conflict.patch"
if (apply_one "$T/conflict.patch" driver yes conflict.patch); then
    echo 'FAIL: conflict accepted'; exit 1
fi
# A full kernel path is accepted only if it resolves inside Nouveau.
sed "s|a/test.c|a/$DRIVER/test.c|g; s|b/test.c|b/$DRIVER/test.c|g; s/-old/-new/; s/+new/+final/" "$T/change.patch" > "$T/kernel.patch"
apply_one "$T/kernel.patch" kernel yes kernel.patch
[[ "$(cat "$SRC/$DRIVER/test.c")" == final ]]
# A patch touching another driver must not even reach git apply.
sed 's|a/test.c|a/drivers/ata/ahci.c|g; s|b/test.c|b/drivers/ata/ahci.c|g' "$T/change.patch" > "$T/outside.patch"
if (apply_one "$T/outside.patch" kernel yes outside.patch); then
    echo 'FAIL: out-of-driver patch accepted'; exit 1
fi
# GNU diff -ruN creation with timestamp, as used in nouveau-dkms.
cat > "$T/new.patch" <<'PATCH'
diff -ruN a/new.c b/new.c
--- a/new.c	1970-01-01 00:00:00.000000000 +0000
+++ b/new.c	2026-12-01 00:00:00.000000000 +0000
@@ -0,0 +1 @@
+new source
PATCH
apply_one "$T/new.patch" driver no new.patch
[[ "$(cat "$SRC/$DRIVER/new.c")" == 'new source' ]]
[[ "$(local_git status --porcelain)" == '' ]]
echo 'PASS: variant mapping, forward/reverse checks, conflict rejection, kernel-root path, out-of-driver rejection and file creation.'
