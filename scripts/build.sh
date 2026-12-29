#!/usr/bin/env bash
set -e

: "${SOURCE_TYPE:?}"
: "${KERNEL_SRC:?}"
: "${WORK_DIR:?}"
: "${DEFCONFIG:?}"
: "${CLANG_DIR:?}"

OUT_DIR="${WORK_DIR}/out"
START=$(date +%s)

export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-joao-lisa}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-github}"
export HOSTLDFLAGS="-fuse-ld=lld"
export PATH="${CLANG_DIR}/bin:$PATH"

if command -v ccache &>/dev/null; then _CC="ccache clang"; else _CC="clang"; fi

MAKE_FLAGS=(
  -j$(nproc)
  O="${OUT_DIR}/dist"
  ARCH=arm64
  LLVM=1
  LLVM_IAS=1
  CC="$_CC"
  LD=ld.lld
  AR=llvm-ar
  NM=llvm-nm
  OBJCOPY=llvm-objcopy
  OBJDUMP=llvm-objdump
  STRIP=llvm-strip
  OBJSIZE=llvm-size
  READELF=llvm-readelf
  CROSS_COMPILE=aarch64-linux-gnu-
  HOSTLDFLAGS="$HOSTLDFLAGS"
  KBUILD_BUILD_USER="$KBUILD_BUILD_USER"
  KBUILD_BUILD_HOST="$KBUILD_BUILD_HOST"
  KCFLAGS="-pipe -fno-strict-aliasing -fno-common -Wno-error -Wno-unknown-warning-option -Wno-array-bounds -Wno-stringop-overflow -Wno-mismatched-function-types -Wno-unused-variable -Wno-misleading-indentation -Wno-incompatible-function-pointer-types"
  LLVM_PARALLEL_LINK_JOBS=2
)

set -o pipefail
mkdir -p "${OUT_DIR}/dist"
cd "$KERNEL_SRC"

LOG="/tmp/build_${SOURCE_TYPE}.log"

echo "[${SOURCE_TYPE^^}] Building defconfig: $DEFCONFIG"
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

for _EXTRA in \
  "arch/arm64/configs/vendor/ext_config/moto-kalama.config" \
  "arch/arm64/configs/vendor/ext_config/moto-kalama-gki.config" \
  "arch/arm64/configs/vendor/ext_config/moto-kalama-rtwo.config"; do
  if [ -f "$_EXTRA" ]; then
    echo "[${SOURCE_TYPE^^}] Merging extra fragment: $_EXTRA"
    KCONFIG_CONFIG="${OUT_DIR}/dist/.config" \
      scripts/kconfig/merge_config.sh -m \
      "${OUT_DIR}/dist/.config" "$_EXTRA"
    make "${MAKE_FLAGS[@]}" olddefconfig
    _FRAG_MERGED=true
  else
    echo "[${SOURCE_TYPE^^}] Extra fragment not found, skipping: $_EXTRA"
  fi
done

echo "[MOTO] Re-enforcing 6.18 production flags, LTO_NONE, ZRAM lz4, and TCP BBR..."
sed -i 's/console=ttynull //' "${OUT_DIR}/dist/.config"
./scripts/config --file "${OUT_DIR}/dist/.config" \
  -d RUST \
  -d DEBUG_INFO_BTF \
  -e ASHMEM \
  -e DRM_SIMPLEDRM \
  -e CFI_PERMISSIVE \
  -d UBSAN_TRAP \
  -d BOOTLOG_RAWDUMP \
  -d PID_NS \
  -e DEVTMPFS \
  -d DEVTMPFS_MOUNT \
  -d PSTORE_RAM \
  -m PSTORE_ZONE \
  -m PSTORE_BLK \
  --set-str PSTORE_BLK_BLKDEV "/dev/sde15" \
  --set-val PSTORE_BLK_KMSG_SIZE 256 \
  --set-val PSTORE_BLK_CONSOLE_SIZE 256 \
  --set-val PSTORE_BLK_PMSG_SIZE 0 \
  --set-val PSTORE_BLK_MAX_REASON 4 \
  -d LTO_CLANG \
  -e LTO_NONE \
  -d LTO_CLANG_THIN \
  -d LTO_CLANG_FULL \
  -d THINLTO \
  -d ZRAM_DEF_COMP_LZORLE \
  -d ZRAM_DEF_COMP_ZSTD \
  -e ZRAM_DEF_COMP_LZ4 \
  -d ZRAM_DEF_COMP_LZO \
  --set-str ZRAM_DEF_COMP "lz4" \
  -e TCP_CONG_ADVANCED \
  -e TCP_CONG_BBR \
  -e TCP_CONG_WESTWOOD \
  -e NET_SCH_FQ \
  -d DEFAULT_CUBIC \
  -d DEFAULT_WESTWOOD \
  -e DEFAULT_BBR \
  --set-str DEFAULT_TCP_CONG "bbr"
make "${MAKE_FLAGS[@]}" olddefconfig

echo "[${SOURCE_TYPE^^}] Building Image and modules..."
if ! make "${MAKE_FLAGS[@]}" Image modules 2>&1 | tee "$LOG"; then
  echo "[FAIL] ${SOURCE_TYPE^^} build failed:"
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
