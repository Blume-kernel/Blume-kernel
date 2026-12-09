#!/usr/bin/env bash
set -e

: "${SOURCE_TYPE:?}"
: "${KERNEL_SRC:?}"
: "${WORK_DIR:?}"
: "${DEFCONFIG:?}"
: "${CLANG_DIR:?}"

DEVICE_MODEL="${DEVICE_MODEL:-${DEFCONFIG%_defconfig}}"
OUT_DIR="${WORK_DIR}/out"
START=$(date +%s)

export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-joao-lisa}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-github}"
export PATH="${CLANG_DIR}/bin:$PATH"

if command -v ccache &>/dev/null; then _CC="ccache clang"; else _CC="clang"; fi

MAKE_FLAGS=(
  -j$(nproc)
  O="${OUT_DIR}/dist"
  ARCH=arm64
  SUBARCH=arm64
  LLVM=1
  LLVM_IAS=1
  CC="$_CC"
  CLANG_TRIPLE=aarch64-linux-gnu-
  LD=ld.lld
  AR=llvm-ar
  NM=llvm-nm
  OBJCOPY=llvm-objcopy
  OBJDUMP=llvm-objdump
  STRIP=llvm-strip
  OBJSIZE=llvm-size
  READELF=llvm-readelf
  CROSS_COMPILE=aarch64-linux-gnu-
  CROSS_COMPILE_ARM32=arm-linux-gnueabi-
  TARGET_BOARD_PLATFORM=kalama
  KBUILD_BUILD_USER="$KBUILD_BUILD_USER"
  KBUILD_BUILD_HOST="$KBUILD_BUILD_HOST"
  KCFLAGS="-pipe -fno-strict-aliasing -fno-common -Wno-error -Wno-unknown-warning-option -Wno-array-bounds -Wno-stringop-overflow -Wno-mismatched-function-types -Wno-unused-variable -Wno-misleading-indentation -Wno-incompatible-function-pointer-types"
  LLVM_PARALLEL_LINK_JOBS=2
)

set -o pipefail
mkdir -p "${OUT_DIR}/dist"
cd "$KERNEL_SRC"

LOG="/tmp/build_${SOURCE_TYPE}_${DEVICE_MODEL}.log"

echo "[${SOURCE_TYPE^^}] Building defconfig: $DEFCONFIG (device: $DEVICE_MODEL)"
make "${MAKE_FLAGS[@]}" "$DEFCONFIG"

_FRAG_MERGED=false
if [ -n "${CLO_FRAGMENT:-}" ] && [ -f "arch/arm64/configs/${CLO_FRAGMENT}" ]; then
  echo "[${SOURCE_TYPE^^}] Merging platform fragment: $CLO_FRAGMENT"
  KCONFIG_CONFIG="${OUT_DIR}/dist/.config" \
    scripts/kconfig/merge_config.sh -m \
    "${OUT_DIR}/dist/.config" \
    "arch/arm64/configs/${CLO_FRAGMENT}"
  make "${MAKE_FLAGS[@]}" olddefconfig
  _FRAG_MERGED=true
fi

# When building from a generic base defconfig (e.g. gki_defconfig), merge Samsung SM8550 fragments.
# When using pre-merged LineageOS defconfigs (dm1q_defconfig, dm2q_defconfig, dm3q_defconfig),
# these fragments are already included before Blume's setup-configs overrides.
if [ "$DEFCONFIG" = "gki_defconfig" ]; then
  for _EXTRA in \
    "arch/arm64/configs/vendor/kalama_GKI.config" \
    "arch/arm64/configs/vendor/samsung/kalama_GKI_sec.config" \
    "arch/arm64/configs/vendor/samsung/${DEVICE_MODEL}.config"; do
    if [ -f "$_EXTRA" ]; then
      echo "[${SOURCE_TYPE^^}] Merging Samsung fragment: $_EXTRA"
      KCONFIG_CONFIG="${OUT_DIR}/dist/.config" \
        scripts/kconfig/merge_config.sh -m \
        "${OUT_DIR}/dist/.config" "$_EXTRA"
      make "${MAKE_FLAGS[@]}" olddefconfig
      _FRAG_MERGED=true
    else
      echo "[${SOURCE_TYPE^^}] Fragment not found, skipping: $_EXTRA"
    fi
  done
fi

echo "[${SOURCE_TYPE^^}] Enforcing ThinLTO, LZ4 ZRAM, and BBRv3 TCP..."
./scripts/config --file "${OUT_DIR}/dist/.config" \
  -e LTO_CLANG \
  -d LTO_NONE \
  -e LTO_CLANG_THIN \
  -d LTO_CLANG_FULL \
  -e THINLTO \
  -d ZRAM_DEF_COMP_LZORLE \
  -d ZRAM_DEF_COMP_ZSTD \
  -e ZRAM_DEF_COMP_LZ4 \
  -d ZRAM_DEF_COMP_LZO \
  --set-str ZRAM_DEF_COMP "lz4" \
  -e TCP_CONG_ADVANCED \
  -e TCP_CONG_BBR \
  -e TCP_CONG_BBR3 \
  -e TCP_CONG_WESTWOOD \
  -e TCP_CONG_BIC \
  -e NET_SCH_FQ \
  -d DEFAULT_CUBIC \
  -d DEFAULT_WESTWOOD \
  -d DEFAULT_BBR \
  -d DEFAULT_BIC \
  -d DEFAULT_HTCP \
  -d DEFAULT_RENO \
  -e DEFAULT_BBR3 \
  --set-str DEFAULT_TCP_CONG "bbr3"
make "${MAKE_FLAGS[@]}" olddefconfig

echo "[${SOURCE_TYPE^^}] Building Image for ${DEVICE_MODEL}..."
if ! make "${MAKE_FLAGS[@]}" Image 2>&1 | tee "$LOG"; then
  echo "[FAIL] ${SOURCE_TYPE^^} (${DEVICE_MODEL}) build failed:"
  tail -100 "$LOG"
  exit 1
fi

if [ -f "${OUT_DIR}/dist/arch/arm64/boot/Image" ]; then
  cp "${OUT_DIR}/dist/arch/arm64/boot/Image" "${OUT_DIR}/dist/Image"
  echo "[${SOURCE_TYPE^^}] Image copied to ${OUT_DIR}/dist/Image"
else
  echo "[FAIL] Image file not found in build directory!"
  exit 1
fi

DURATION=$(( $(date +%s) - START ))
echo "✅ Build done in $((DURATION/60))m $((DURATION%60))s"
echo "duration=$DURATION" >> "${GITHUB_OUTPUT:-/dev/null}"
