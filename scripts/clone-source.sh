#!/usr/bin/env bash
set -e

: "${SOURCE_TYPE:?}"
: "${KERNEL_SRC:=$WORK_DIR/kernel_src}"

mkdir -p "$KERNEL_SRC"

case "$SOURCE_TYPE" in

  samsung)
    SAMSUNG_REPO="https://github.com/LineageOS/android_kernel_samsung_sm8550.git"
    PINS_FILE="${WORK_DIR:-$(pwd)}/sources/source-pins.json"
    SAMSUNG_BRANCH=$(jq -r '.samsung_branch // "lineage-24.0"' "$PINS_FILE" 2>/dev/null || echo "lineage-24.0")
    SAMSUNG_COMMIT=$(jq -r '.samsung_commit // ""' "$PINS_FILE" 2>/dev/null || echo "")
    TARGET_REF="${SAMSUNG_COMMIT:-$SAMSUNG_BRANCH}"
    if [ "${SAMSUNG_CACHE_HIT}" = "true" ] && [ -d "$KERNEL_SRC/.git" ]; then
      echo "[Samsung] Cache hit — fetching $TARGET_REF ..."
      git -C "$KERNEL_SRC" remote set-url origin "$SAMSUNG_REPO"
      for attempt in 1 2 3; do
        git -C "$KERNEL_SRC" fetch origin --depth=1 "$TARGET_REF" && \
          git -C "$KERNEL_SRC" reset --hard FETCH_HEAD && \
          git -C "$KERNEL_SRC" clean -fdx && break
        echo "⚠️ Fetch attempt $attempt failed, retrying in 30s..."
        sleep 30
      done
    else
      echo "[Samsung] Cloning $SAMSUNG_REPO @ $TARGET_REF ..."
      for attempt in 1 2 3; do
        rm -rf "$KERNEL_SRC" && mkdir -p "$KERNEL_SRC"
        git -C "$KERNEL_SRC" init -q && \
          git -C "$KERNEL_SRC" remote add origin "$SAMSUNG_REPO" && \
          git -C "$KERNEL_SRC" fetch origin --depth=1 "$TARGET_REF" && \
          git -C "$KERNEL_SRC" checkout -f FETCH_HEAD && break
        echo "⚠️ Attempt $attempt failed, retrying in 30s..."
        sleep 30
      done
    fi
    ;;

  *)
    echo "[ERROR] Unknown source type: $SOURCE_TYPE"
    exit 1
    ;;
esac

echo "[OK] Source cloned → $KERNEL_SRC"
echo "KERNEL_SRC=$KERNEL_SRC" >> "${GITHUB_ENV:-/dev/null}"
