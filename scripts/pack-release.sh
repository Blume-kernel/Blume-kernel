#!/usr/bin/env bash
set -e

: "${ZIP_MODE:-per-variant}"
: "${BUILD_TYPE:-stable}"
: "${DATE_TAG:=$(date +'%Y%m%d')}"
: "${KERNEL_VERSION:-5.15.x}"

AK3_REPO="https://github.com/osm0sis/AnyKernel3"
mkdir -p ./release_zips

if [ "$ZIP_MODE" = "aio" ] || [ "$ZIP_MODE" = "both" ]; then
  [ "$BUILD_TYPE" = "testing" ] && SUFFIX="-testing" || SUFFIX=""
  _series=$(echo "${KERNEL_VERSION:-5.15.x}" | grep -oP '^\d+\.\d+' || echo "5.15")

  for MODEL in dm1q dm2q dm3q; do
    KSU_DIR="./artifacts/blume-kernel-${MODEL}-ksu-next"
    VAN_DIR="./artifacts/blume-kernel-${MODEL}-vanilla"
    [ -d "$KSU_DIR" ] || [ -d "$VAN_DIR" ] || continue

    AIO_NAME="AK3-Blume-kernel-${MODEL}-${_series}-$(date +'%Y-%m')${SUFFIX}.zip"
    rm -rf ak3_aio
    git clone --depth=1 "$AK3_REPO" ak3_aio

    cp scripts/anykernel.sh ak3_aio/anykernel.sh
    chmod 755 ak3_aio/anykernel.sh
    sed -i "s|^kernel\.string=.*|kernel.string=Blume-kernel \| ${MODEL} \| SM8550|" ak3_aio/anykernel.sh
    sed -i '/^device\.name[0-9]*=/d' ak3_aio/anykernel.sh
    sed -i "/^do\.cleanuponabort=/a device.name1=${MODEL}\ndevice.name2=${MODEL}xxx" ak3_aio/anykernel.sh

    grep -Fqx 'supported.versions=13-17' ak3_aio/anykernel.sh || { echo "[ERROR] AIO installer has incorrect Android support metadata"; exit 1; }
    grep -Eiq "^[[:space:]]*kernel\\.string=blume-kernel[[:space:]]*\\|[[:space:]]*${MODEL}[[:space:]]*\\|[[:space:]]*sm8550[[:space:]]*$" ak3_aio/anykernel.sh || { echo "[ERROR] AIO installer branding is missing for ${MODEL}"; exit 1; }
    grep -Eq '^[[:space:]]*split_boot[[:space:]]*$' ak3_aio/anykernel.sh || { echo "[ERROR] AIO installer does not read the boot image"; exit 1; }
    grep -Eq '^[[:space:]]*flash_boot[[:space:]]*$' ak3_aio/anykernel.sh || { echo "[ERROR] AIO installer does not flash the kernel image"; exit 1; }
    grep -Eq '^[[:space:]]*write_boot[[:space:]]*$' ak3_aio/anykernel.sh || { echo "[ERROR] AIO installer does not rebuild ramdisk boot images"; exit 1; }

    for PAIR in "${KSU_DIR}:Image.blume.ksu" "${VAN_DIR}:Image.blume.vanilla"; do
      ART_DIR="${PAIR%%:*}"
      IMG_NAME="${PAIR##*:}"
      [ -d "$ART_DIR" ] || continue
      ARTIFACT_ZIP=$(find "$ART_DIR" -name "AK3-*.zip" | head -1)
      [ -f "$ARTIFACT_ZIP" ] || continue

      EXTRACT_DIR=$(mktemp -d)
      if unzip -o "$ARTIFACT_ZIP" Image -d "$EXTRACT_DIR/" 2>/dev/null; then
        cp "$EXTRACT_DIR/Image" "ak3_aio/${IMG_NAME}"
      fi
      rm -r -- "$EXTRACT_DIR"
    done

    ls -lh ak3_aio/Image.blume.* 2>/dev/null || { echo "[ERROR] No named images found for ${MODEL}"; exit 1; }
    cd ak3_aio
    zip -r9 "../release_zips/${AIO_NAME}" * -x .git/*
    cd ..
    rm -rf ak3_aio

    SIZE_MB=$(echo "scale=2; $(stat -c%s "./release_zips/${AIO_NAME}") / 1024 / 1024" | bc | sed 's/^\./0./')
    echo "[OK] AIO zip (${MODEL}): $AIO_NAME ($SIZE_MB MB)"
  done
fi

if [ "$ZIP_MODE" = "per-variant" ] || [ "$ZIP_MODE" = "both" ]; then
  find ./artifacts -name "AK3-*.zip" -exec cp {} ./release_zips/ \;
fi

ls -lh ./release_zips/
