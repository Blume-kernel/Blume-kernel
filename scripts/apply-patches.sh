#!/usr/bin/env bash
set -e

: "${KERNEL_SRC:?}"
: "${SOURCE_TYPE:?}"
: "${KSU_TYPE:?}"
: "${BUILD_TYPE:-stable}"
: "${WORK_DIR:=$GITHUB_WORKSPACE}"

source /tmp/apply_patch.sh
cd "$KERNEL_SRC"

WILDKERNELS_REF=$(jq -r '.wildkernels_commit // "main"' "$WORK_DIR/sources/source-pins.json" 2>/dev/null || echo "main")
WILDKERNELS_ROOT="https://raw.githubusercontent.com/WildKernels/kernel_patches/${WILDKERNELS_REF}"
WILDKERNELS_BASE="${WILDKERNELS_ROOT}/common"

# Verified clean against ACK android17-6.18-lts (6.18.67).
# cpufreq_force_schedutil_6.18.patch is intentionally omitted because rtwo uses WALT.
WILDKERNELS_PATCHES=(
  kernfs_stackbuf_6.18.patch
  rcu_unbound_6.18.patch
)

for PATCH in "${WILDKERNELS_PATCHES[@]}"; do
  apply_patch "$WILDKERNELS_BASE/$PATCH" "${PATCH%.patch}"
done

PATCHES_DIR="$WORK_DIR/patches"
if [ -d "$PATCHES_DIR/common" ]; then
  for PATCH in "$PATCHES_DIR/common"/*.patch; do
    [ -f "$PATCH" ] || continue
    apply_patch "$PATCH" "$(basename "$PATCH" .patch)"
  done
fi

if [ -d "$PATCHES_DIR/${SOURCE_TYPE}-only" ]; then
  for PATCH in "$PATCHES_DIR/${SOURCE_TYPE}-only"/*.patch; do
    [ -f "$PATCH" ] || continue
    apply_patch "$PATCH" "$(basename "$PATCH" .patch)"
  done
fi

if [ "$BUILD_TYPE" = "testing" ] && [ -d "$PATCHES_DIR/testing" ]; then
  for PATCH in "$PATCHES_DIR/testing"/*.patch; do
    [ -f "$PATCH" ] || continue
    apply_patch "$PATCH" "$(basename "$PATCH" .patch)"
  done
fi

echo "[OK] All 6.18 patches applied (WildKernels ${WILDKERNELS_REF})"
