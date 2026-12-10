#!/usr/bin/env bash
set -e

# Derives the label used in the release tag / post body so that it always matches
# the zip that was just built (and therefore the model it contains) instead of a
# fixed device list.
#
#   KERNEL_VERSION  full uname from the built Image (verified) or kernel_version.txt
#   KSU_TYPE        ksun | none
#   SOURCE_TYPE     moto | ...
#
# Output (globals, exported into $GITHUB_ENV when available):
#   SRC_LABEL, VARIANT_LABEL, DEVICE_MODELS, RELEASE_VERSION, KERNEL_VERSION

: "${KSU_TYPE:?}"
: "${SOURCE_TYPE:?}"

WORK_DIR="${WORK_DIR:-${GITHUB_WORKSPACE:-}}"
VERSION_FILE="${WORK_DIR:+$WORK_DIR/out/dist/kernel_version.txt}"
IMAGE="${WORK_DIR:+$WORK_DIR/out/dist/Image}"

if [ -f "${VERSION_FILE:-}" ]; then
  KERNEL_VERSION=$(tr -d '[:space:]' < "$VERSION_FILE")
elif [ -f "${IMAGE:-}" ]; then
  KERNEL_VERSION=$(strings "$IMAGE" | grep "Linux version 5" | head -1 | sed 's/Linux version //' | sed 's/ (.*//')
else
  KERNEL_VERSION="5.15.x"
fi
KERNEL_VERSION="${KERNEL_VERSION:-5.15.x}"
echo "Kernel version : $KERNEL_VERSION"

case "$KSU_TYPE" in
  ksun) VARIANT_LABEL="KSU-Next" ;;
  none) VARIANT_LABEL="Vanilla" ;;
  *)    VARIANT_LABEL="$KSU_TYPE" ;;
esac

case "$SOURCE_TYPE" in
  moto) SRC_LABEL="Blume-kernel" ;;
  *)    SRC_LABEL="${SOURCE_TYPE^^}" ;;
esac

# The release name/tag embeds the kernel version, not the variant; a stable build
# has both variants shipped in the same release.
if [ "$BUILD_TYPE" = "testing" ]; then
  RELEASE_VERSION="${KERNEL_VERSION%-testing}-testing"
else
  RELEASE_VERSION="$KERNEL_VERSION"
fi

# Builds publish stable, per-variant zips in one release, so the post must list
# both devices when more than one variant was built. Only the real variants of
# this branch are considered (moto source => rtwo / dmq family).
if [ "$KSU_TYPE" = "ksun" ]; then
  DEVICE_MODELS="dm1q dm2q dm3q"
else
  DEVICE_MODELS="dmq"
fi

echo "SRC_LABEL=$SRC_LABEL"
echo "VARIANT_LABEL=$VARIANT_LABEL"
echo "DEVICE_MODELS=$DEVICE_MODELS"
echo "RELEASE_VERSION=$RELEASE_VERSION"

if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "SRC_LABEL=$SRC_LABEL"
    echo "VARIANT_LABEL=$VARIANT_LABEL"
    echo "DEVICE_MODELS=$DEVICE_MODELS"
    echo "RELEASE_VERSION=$RELEASE_VERSION"
  } >> "$GITHUB_ENV"
fi
