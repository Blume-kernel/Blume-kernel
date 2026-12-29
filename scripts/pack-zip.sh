#!/usr/bin/env bash
set -e

: "${SOURCE_TYPE:?}"
: "${KSU_TYPE:?}"
: "${WORK_DIR:?}"
: "${BUILD_TYPE:-stable}"

AK3_REPO="https://github.com/osm0sis/AnyKernel3"
IMAGE="${WORK_DIR}/out/dist/Image"

[ -f "$IMAGE" ] || { echo "[ERROR] Image not found: $IMAGE"; exit 1; }

VERSION_FILE="${WORK_DIR}/out/dist/kernel_version.txt"
_raw=$([ -f "$VERSION_FILE" ] && tr -d '[:space:]' < "$VERSION_FILE" || echo "6.18.x")
KERNEL_VERSION=$(echo "$_raw" | grep -oP '^\d+\.\d+\.\d+' || echo "$_raw")

case "$SOURCE_TYPE" in
  moto) SRC_LABEL="Blume-kernel" ;;
  *) SRC_LABEL="${SOURCE_TYPE^^}" ;;
esac

case "$KSU_TYPE" in
  ksun) KSU_LABEL="KSU-Next" ;;
  none) KSU_LABEL="Vanilla" ;;
  *) KSU_LABEL="$KSU_TYPE" ;;
esac

[ "$BUILD_TYPE" = "testing" ] && SUFFIX="-testing" || SUFFIX=""
BUILD_DATE=$(date +'%Y%m%d')
ZIP_NAME="AK3-${SRC_LABEL}-${KSU_LABEL}-${KERNEL_VERSION}-$(date +'%Y-%m')${SUFFIX}.zip"

case "$KSU_TYPE" in
  ksun) IMAGE_NAME="Image.blume.ksu" ;;
  none) IMAGE_NAME="Image.blume.vanilla" ;;
  *) IMAGE_NAME="Image" ;;
esac

cd "$WORK_DIR"
git clone --depth=1 "$AK3_REPO" ak3_tmp
AK3_SCRIPT="${WORK_DIR}/scripts/anykernel.sh"
[ -f "$AK3_SCRIPT" ] || { echo "[ERROR] AnyKernel installer not found: $AK3_SCRIPT"; exit 1; }
cp "$AK3_SCRIPT" ak3_tmp/anykernel.sh
grep -Fqx 'supported.versions=13-17' ak3_tmp/anykernel.sh || { echo "[ERROR] Installer has incorrect Android support metadata"; exit 1; }
grep -Eq '^[[:space:]]*split_boot[[:space:]]*$' ak3_tmp/anykernel.sh || { echo "[ERROR] Installer does not read the boot image"; exit 1; }
grep -Eq '^[[:space:]]*flash_boot[[:space:]]*$' ak3_tmp/anykernel.sh || { echo "[ERROR] Installer does not flash the kernel image"; exit 1; }
grep -Eq '^[[:space:]]*write_boot[[:space:]]*$' ak3_tmp/anykernel.sh || { echo "[ERROR] Installer does not rebuild ramdisk boot images"; exit 1; }
cp "$IMAGE" "ak3_tmp/Image"

if [ -f "${WORK_DIR}/out/dist/vendor_dlkm.img" ]; then
  cp "${WORK_DIR}/out/dist/vendor_dlkm.img" "ak3_tmp/vendor_dlkm.img"
  echo "[OK] Bundled vendor_dlkm.img"
fi
if [ -f "${WORK_DIR}/out/dist/system_dlkm.img" ]; then
  cp "${WORK_DIR}/out/dist/system_dlkm.img" "ak3_tmp/system_dlkm.img"
  echo "[OK] Bundled system_dlkm.img"
fi
if [ -d "${WORK_DIR}/out/dist/vendor_ramdisk/lib/modules" ]; then
  mkdir -p "ak3_tmp/vrd_modules/lib"
  cp -a "${WORK_DIR}/out/dist/vendor_ramdisk/lib/modules" "ak3_tmp/vrd_modules/lib/modules"
  echo "[OK] Bundled vrd_modules/lib/modules"
fi

cd ak3_tmp
zip -r9 "../${ZIP_NAME}" * -x .git/*
cd ..
rm -rf ak3_tmp

SIZE_MB=$(echo "scale=2; $(stat -c%s "$ZIP_NAME") / 1024 / 1024" | bc | sed 's/^\./0./')
echo "[OK] Packed: $ZIP_NAME ($SIZE_MB MB)"

echo "ZIP_NAME=$ZIP_NAME" >> "${GITHUB_ENV:-/dev/null}"
echo "ZIP_SIZE_MB=$SIZE_MB" >> "${GITHUB_ENV:-/dev/null}"
echo "DATE_TAG=$BUILD_DATE" >> "${GITHUB_ENV:-/dev/null}"
echo "IMAGE_NAME=$IMAGE_NAME" >> "${GITHUB_ENV:-/dev/null}"
