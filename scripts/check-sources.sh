#!/usr/bin/env bash
set -e

. "$(dirname "$0")/lts-resolve.sh"

PINS_FILE="sources/source-pins.json"

_curl() { curl -sfL --retry 3 --retry-delay 2 "$@" || echo ""; }
_gh_curl() {
  curl -sfL --retry 3 --retry-delay 2 \
    ${GITHUB_TOKEN:+-H "Authorization: Bearer ${GITHUB_TOKEN}"} \
    -H "Accept: application/vnd.github+json" "$@" || echo ""
}
_pin() { jq -r ".${1} // \"unknown\"" "$PINS_FILE" 2>/dev/null || echo "unknown"; }

PIN_KSUN=$(_pin "ksun_tag")
PIN_SUSFS=$(_pin "susfs_tag")
PIN_SUSFS_KVER=$(_pin "susfs_kernel_version")
PIN_WILDKERNELS=$(_pin "wildkernels_commit")

KSUN_TAG=$(_gh_curl "https://api.github.com/repos/KernelSU-Next/KernelSU-Next/tags?per_page=1" | jq -r 'if type=="array" and length>0 then .[0].name else "unknown" end' 2>/dev/null || echo "unknown")
[ -n "$KSUN_TAG" ] && [ "$KSUN_TAG" != "null" ] && [ "$KSUN_TAG" != "unknown" ] || KSUN_TAG="$PIN_KSUN"

SUSFS_TAG=$(_gh_curl "https://api.github.com/repos/sidex15/susfs4ksu-module/tags?per_page=1" | jq -r 'if type=="array" and length>0 then .[0].name else "unknown" end' 2>/dev/null || echo "unknown")
[ -n "$SUSFS_TAG" ] && [ "$SUSFS_TAG" != "null" ] && [ "$SUSFS_TAG" != "unknown" ] || SUSFS_TAG="$PIN_SUSFS"

WILDKERNELS_COMMIT=$(_gh_curl "https://api.github.com/repos/WildKernels/kernel_patches/commits/main" | jq -r '.sha // "unknown"' 2>/dev/null || echo "unknown")
[ -n "$WILDKERNELS_COMMIT" ] && [ "$WILDKERNELS_COMMIT" != "null" ] && [ "$WILDKERNELS_COMMIT" != "unknown" ] || WILDKERNELS_COMMIT="$PIN_WILDKERNELS"

PIN_SAMSUNG_BRANCH=$(_pin "samsung_branch")
[ "$PIN_SAMSUNG_BRANCH" != "unknown" ] || PIN_SAMSUNG_BRANCH="lineage-24.0"
PIN_SAMSUNG_SUB=$(_pin "samsung_sublevel")
PIN_SAMSUNG_COMMIT=$(_pin "samsung_commit")
[ "$PIN_SAMSUNG_COMMIT" != "unknown" ] || PIN_SAMSUNG_COMMIT="36ffdaa5a4e2bff6e66812b444874b0cb6133fa9"
PIN_GKI_LTS_BASE=$(_pin "gki_lts_base_commit")
[ "$PIN_GKI_LTS_BASE" != "unknown" ] || PIN_GKI_LTS_BASE="56b6e17ad4b1ae9c93ee3935bff5ffe3ed378568"
PIN_GKI_LTS_COMMIT=$(_pin "gki_lts_commit")
[ "$PIN_GKI_LTS_COMMIT" != "unknown" ] || PIN_GKI_LTS_COMMIT="$PIN_GKI_LTS_BASE"

# Track LineageOS/android_kernel_samsung_sm8550 HEAD
SAMSUNG_COMMIT=$(git ls-remote "https://github.com/LineageOS/android_kernel_samsung_sm8550.git" "refs/heads/${PIN_SAMSUNG_BRANCH}" 2>/dev/null | awk '{print $1}' | head -1)
[ -n "$SAMSUNG_COMMIT" ] || SAMSUNG_COMMIT="$PIN_SAMSUNG_COMMIT"

# Track upstream Google android13-5.15-lts (5.15.227, ...)
GKI_LTS_COMMIT=$(git ls-remote "https://android.googlesource.com/kernel/common" "refs/heads/android13-5.15-lts" 2>/dev/null | awk '{print $1}' | head -1)
[ -n "$GKI_LTS_COMMIT" ] || GKI_LTS_COMMIT="$PIN_GKI_LTS_COMMIT"

# Google LTS target version (branch HEAD)
GKI_MK_B64=$(_curl "https://android.googlesource.com/kernel/common/+/${GKI_LTS_COMMIT}/Makefile?format=TEXT")
if [ -n "$GKI_MK_B64" ]; then
  GKI_RAW=$(printf '%s' "$GKI_MK_B64" | base64 -d 2>/dev/null || echo "")
else
  GKI_RAW=""
fi

SAMSUNG_TREE_RAW=$(_curl "https://raw.githubusercontent.com/LineageOS/android_kernel_samsung_sm8550/${SAMSUNG_COMMIT}/Makefile")

if [ -z "$GKI_RAW" ]; then
  GKI_RAW="$SAMSUNG_TREE_RAW"
fi

SAMSUNG_SUB=$(printf '%s' "$GKI_RAW" | _parse_makefile_version)
[ -n "$SAMSUNG_SUB" ] || SAMSUNG_SUB="$PIN_SAMSUNG_SUB"

# Version actually present in the pinned Samsung tree. Used to refresh the LTS diff base
# so a vendor branch bump does not replay patches that are already merged.
SAMSUNG_TREE_SUB=$(printf '%s' "$SAMSUNG_TREE_RAW" | _parse_makefile_version)
REFRESHED_GKI_LTS_BASE="$PIN_GKI_LTS_BASE"
if [ -n "$SAMSUNG_TREE_SUB" ]; then
  PIN_BASE_VER=$(_lts_version_of "$PIN_GKI_LTS_BASE" || true)
  if [ "$PIN_BASE_VER" != "$SAMSUNG_TREE_SUB" ]; then
    DERIVED_BASE=$(_lts_commit_for_version "$SAMSUNG_TREE_SUB" || true)
    if [ -n "$DERIVED_BASE" ]; then
      REFRESHED_GKI_LTS_BASE="$DERIVED_BASE"
    fi
  fi
fi

SUSFS_KERNEL_VER=$(_curl "https://gitlab.com/simonpunk/susfs4ksu/-/raw/gki-android13-5.15/kernel_patches/include/linux/susfs.h" | awk -F'"' '/^#define SUSFS_VERSION / {print $2; exit}')
SUSFS_KERNEL_VER="${SUSFS_KERNEL_VER:-${PIN_SUSFS_KVER:-v2.4.0}}"

UPDATES=()
SHOULD_BUILD="false"

if [ "$SAMSUNG_COMMIT" != "unknown" ] && [ "$SAMSUNG_COMMIT" != "$PIN_SAMSUNG_COMMIT" ]; then
  UPDATES+=("samsung-sm8550: ${PIN_SAMSUNG_COMMIT:0:9} -> ${SAMSUNG_COMMIT:0:9}")
  SHOULD_BUILD="true"
fi

if [ "$SAMSUNG_SUB" != "unknown" ] && [ "$SAMSUNG_SUB" != "$PIN_SAMSUNG_SUB" ]; then
  UPDATES+=("kernel-lts: ${PIN_SAMSUNG_SUB} -> ${SAMSUNG_SUB}")
  SHOULD_BUILD="true"
elif [ "$GKI_LTS_COMMIT" != "$PIN_GKI_LTS_COMMIT" ]; then
  UPDATES+=("gki-lts: ${PIN_GKI_LTS_COMMIT:0:9} -> ${GKI_LTS_COMMIT:0:9} (${SAMSUNG_SUB})")
  SHOULD_BUILD="true"
fi

if [ "$REFRESHED_GKI_LTS_BASE" != "$PIN_GKI_LTS_BASE" ]; then
  UPDATES+=("lts-base: ${PIN_GKI_LTS_BASE:0:9} -> ${REFRESHED_GKI_LTS_BASE:0:9} (${SAMSUNG_TREE_SUB})")
  SHOULD_BUILD="true"
fi

if [ "$KSUN_TAG" != "unknown" ] && [ "$KSUN_TAG" != "$PIN_KSUN" ]; then
  UPDATES+=("ksu-next: ${PIN_KSUN} -> ${KSUN_TAG}")
  SHOULD_BUILD="true"
fi

if [ "$SUSFS_TAG" != "unknown" ] && [ "$SUSFS_TAG" != "$PIN_SUSFS" ]; then
  UPDATES+=("susfs: ${PIN_SUSFS} -> ${SUSFS_TAG}")
  SHOULD_BUILD="true"
fi

if [ "$SUSFS_KERNEL_VER" != "unknown" ] && [ "$SUSFS_KERNEL_VER" != "$PIN_SUSFS_KVER" ]; then
  UPDATES+=("susfs-kernel: ${PIN_SUSFS_KVER} -> ${SUSFS_KERNEL_VER}")
  SHOULD_BUILD="true"
fi

if [ "$WILDKERNELS_COMMIT" != "unknown" ] && [ "$WILDKERNELS_COMMIT" != "$PIN_WILDKERNELS" ]; then
  UPDATES+=("wildkernels: ${PIN_WILDKERNELS:0:9} -> ${WILDKERNELS_COMMIT:0:9}")
fi

if [ "${#UPDATES[@]}" -gt 0 ]; then
  HAS_UPDATE="true"
  UPDATE_DETAIL=$(printf '%s\n' "${UPDATES[@]}")
else
  HAS_UPDATE="false"
  UPDATE_DETAIL=""
fi

{
  echo "CHECK_KSUN_TAG=${KSUN_TAG}"
  echo "CHECK_SUSFS_TAG=${SUSFS_TAG}"
  echo "CHECK_SUSFS_KERNEL_VER=${SUSFS_KERNEL_VER}"
  echo "CHECK_WILDKERNELS_COMMIT=${WILDKERNELS_COMMIT}"
  echo "CHECK_SAMSUNG_BRANCH=${PIN_SAMSUNG_BRANCH}"
  echo "CHECK_SAMSUNG_SUB=${SAMSUNG_SUB}"
  echo "CHECK_SAMSUNG_COMMIT=${SAMSUNG_COMMIT}"
  echo "CHECK_SAMSUNG_TREE_SUB=${SAMSUNG_TREE_SUB}"
  echo "CHECK_GKI_LTS_BASE=${REFRESHED_GKI_LTS_BASE}"
  echo "CHECK_GKI_LTS_COMMIT=${GKI_LTS_COMMIT}"
  echo "HAS_UPDATE=${HAS_UPDATE}"
  echo "SHOULD_BUILD=${SHOULD_BUILD}"
  echo "UPDATE_DETAIL<<EOF"
  echo "$UPDATE_DETAIL"
  echo "EOF"
} >> "${GITHUB_ENV:-/dev/null}"

echo "[OK] Source check complete (HAS_UPDATE=${HAS_UPDATE}, SHOULD_BUILD=${SHOULD_BUILD})"
