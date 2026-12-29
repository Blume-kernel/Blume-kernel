#!/usr/bin/env bash
set -e

: "${SOURCE_TYPE:?}"
: "${KERNEL_SRC:=$WORK_DIR/kernel_src}"

mkdir -p "$KERNEL_SRC"

case "$SOURCE_TYPE" in

  moto)
    MOTO_REPO="https://github.com/ctOS-rtwo/android_kernel_motorola_sm8550"
    PINS_FILE="${WORK_DIR:-$(pwd)}/sources/source-pins.json"
    MOTO_BRANCH=$(jq -r '.moto_branch // "6.18"' "$PINS_FILE" 2>/dev/null || echo "6.18")
    MOTO_COMMIT=$(jq -r '.moto_commit // "9daa0e4bb7f994c5b9bdcad56ecce8a7a031f0eb"' "$PINS_FILE" 2>/dev/null || echo "9daa0e4bb7f994c5b9bdcad56ecce8a7a031f0eb")
    MOTO_REF="${MOTO_COMMIT:-$MOTO_BRANCH}"
    [ "$MOTO_REF" != "null" ] && [ -n "$MOTO_REF" ] || MOTO_REF="$MOTO_BRANCH"
    if [ "${MOTO_CACHE_HIT}" = "true" ] && [ -d "$KERNEL_SRC/.git" ]; then
      echo "[Moto] Cache hit — fetching $MOTO_REF from $MOTO_REPO ..."
      git -C "$KERNEL_SRC" remote set-url origin "$MOTO_REPO"
      for attempt in 1 2 3; do
        git -C "$KERNEL_SRC" fetch origin --depth=1 "$MOTO_REF" && \
          git -C "$KERNEL_SRC" reset --hard FETCH_HEAD && \
          git -C "$KERNEL_SRC" clean -fdx && break
        echo "⚠️ Fetch attempt $attempt failed, retrying in 30s..."
        sleep 30
      done
    else
      echo "[Moto] Cloning $MOTO_REPO @ $MOTO_REF ..."
      for attempt in 1 2 3; do
        rm -rf "$KERNEL_SRC" && mkdir -p "$KERNEL_SRC"
        git -C "$KERNEL_SRC" init -q && \
          git -C "$KERNEL_SRC" remote add origin "$MOTO_REPO" && \
          git -C "$KERNEL_SRC" fetch origin --depth=1 "$MOTO_REF" && \
          git -C "$KERNEL_SRC" checkout -f FETCH_HEAD && break
        echo "⚠️ Attempt $attempt failed, retrying in 30s..."
        sleep 30
      done
    fi

    SRC_PARENT="$(dirname "$KERNEL_SRC")"
    MODULES_SRC="${SRC_PARENT}/android_kernel_motorola_sm8550-modules"
    COMMON_SRC="${SRC_PARENT}/android_device_motorola_sm8550-common"

    MOTO_MODULES_REPO="https://github.com/ctOS-rtwo/android_kernel_motorola_sm8550-modules"
    MOTO_MODULES_BRANCH=$(jq -r '.moto_modules_branch // "6.18"' "$PINS_FILE" 2>/dev/null || echo "6.18")
    MOTO_MODULES_COMMIT=$(jq -r '.moto_modules_commit // empty' "$PINS_FILE" 2>/dev/null || true)
    MOTO_MODULES_REF="${MOTO_MODULES_COMMIT:-$MOTO_MODULES_BRANCH}"
    [ "$MOTO_MODULES_REF" != "null" ] && [ -n "$MOTO_MODULES_REF" ] || MOTO_MODULES_REF="$MOTO_MODULES_BRANCH"

    echo "[Moto] Cloning $MOTO_MODULES_REPO @ $MOTO_MODULES_REF ..."
    for attempt in 1 2 3; do
      rm -rf "$MODULES_SRC" && mkdir -p "$MODULES_SRC"
      git -C "$MODULES_SRC" init -q && \
        git -C "$MODULES_SRC" remote add origin "$MOTO_MODULES_REPO" && \
        git -C "$MODULES_SRC" fetch origin --depth=1 "$MOTO_MODULES_REF" && \
        git -C "$MODULES_SRC" checkout -f FETCH_HEAD && break
      echo "⚠️ Modules clone attempt $attempt failed, retrying in 30s..."
      sleep 30
    done

    MOTO_COMMON_REPO="https://github.com/ctOS-rtwo/android_device_motorola_sm8550-common"
    MOTO_COMMON_BRANCH=$(jq -r '.moto_common_branch // "6.18"' "$PINS_FILE" 2>/dev/null || echo "6.18")
    MOTO_COMMON_COMMIT=$(jq -r '.moto_common_commit // empty' "$PINS_FILE" 2>/dev/null || true)
    MOTO_COMMON_REF="${MOTO_COMMON_COMMIT:-$MOTO_COMMON_BRANCH}"
    [ "$MOTO_COMMON_REF" != "null" ] && [ -n "$MOTO_COMMON_REF" ] || MOTO_COMMON_REF="$MOTO_COMMON_BRANCH"

    echo "[Moto] Cloning $MOTO_COMMON_REPO @ $MOTO_COMMON_REF ..."
    for attempt in 1 2 3; do
      rm -rf "$COMMON_SRC" && mkdir -p "$COMMON_SRC"
      git -C "$COMMON_SRC" init -q && \
        git -C "$COMMON_SRC" remote add origin "$MOTO_COMMON_REPO" && \
        git -C "$COMMON_SRC" fetch origin --depth=1 "$MOTO_COMMON_REF" && \
        git -C "$COMMON_SRC" checkout -f FETCH_HEAD && break
      echo "⚠️ Common clone attempt $attempt failed, retrying in 30s..."
      sleep 30
    done

    echo "MODULES_SRC=$MODULES_SRC" >> "${GITHUB_ENV:-/dev/null}"
    echo "COMMON_SRC=$COMMON_SRC" >> "${GITHUB_ENV:-/dev/null}"
    echo "[OK] Modules cloned → $MODULES_SRC"
    echo "[OK] Common cloned → $COMMON_SRC"
    ;;

  *)
    echo "[ERROR] Unknown source type: $SOURCE_TYPE"
    exit 1
    ;;
esac

echo "[OK] Source cloned → $KERNEL_SRC"
echo "KERNEL_SRC=$KERNEL_SRC" >> "${GITHUB_ENV:-/dev/null}"
