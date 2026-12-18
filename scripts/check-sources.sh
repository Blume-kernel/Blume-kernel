#!/usr/bin/env bash
set -e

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

PIN_MOTO=$(_pin "moto_sublevel")
PIN_MOTO_COMMIT=$(_pin "moto_commit")
[ "$PIN_MOTO_COMMIT" != "unknown" ] || PIN_MOTO_COMMIT="13a9dd56c42b7d708542afab690ee7e419f0dc3a"
PIN_GKI_LTS_BASE=$(_pin "gki_lts_base_commit")
[ "$PIN_GKI_LTS_BASE" != "unknown" ] || PIN_GKI_LTS_BASE="0d108e1e8c7b51616fafc1e0c9bef100c9d97d86"
PIN_GKI_LTS_COMMIT=$(_pin "gki_lts_commit")
[ "$PIN_GKI_LTS_COMMIT" != "unknown" ] || PIN_GKI_LTS_COMMIT="$PIN_GKI_LTS_BASE"

# Track upstream Google android13-5.15-lts (5.15.226, 5.15.227, ...)
GKI_LTS_COMMIT=$(git ls-remote "https://android.googlesource.com/kernel/common" "refs/heads/android13-5.15-lts" 2>/dev/null | awk '{print $1}' | head -1)
[ -n "$GKI_LTS_COMMIT" ] || GKI_LTS_COMMIT="$PIN_GKI_LTS_COMMIT"

GKI_MK_B64=$(_curl "https://android.googlesource.com/kernel/common/+/${GKI_LTS_COMMIT}/Makefile?format=TEXT")
if [ -n "$GKI_MK_B64" ]; then
  MOTO_RAW=$(printf '%s' "$GKI_MK_B64" | base64 -d 2>/dev/null || echo "")
else
  MOTO_RAW=""
fi

if [ -z "$MOTO_RAW" ]; then
  MOTO_RAW=$(_curl "https://raw.githubusercontent.com/ctOS-rtwo/android_kernel_motorola_sm8550/${PIN_MOTO_COMMIT}/Makefile")
fi

MOTO_SUB=$(echo "$MOTO_RAW" | awk -F' *= *' '/^VERSION / {v=$2} /^PATCHLEVEL / {p=$2} /^SUBLEVEL / {s=$2} END {if (v && p && s) print "v"v"."p"."s; else print "unknown"}')
[ -n "$MOTO_SUB" ] && [ "$MOTO_SUB" != "unknown" ] || MOTO_SUB="$PIN_MOTO"

# [lts-merge-pin] Pin the exact "Merge 5.15.N into android13-5.15-lts" commit,
# never the moving branch tip (which can contain post-merge cherry-picks).
LTS_MERGE=$(python3 - <<'PYEOF' 2>/dev/null || true
import json, re, urllib.request
url = "https://android.googlesource.com/kernel/common/+log/refs/heads/android13-5.15-lts?format=JSON&n=500"
raw = urllib.request.urlopen(url, timeout=60).read().decode()
for c in json.loads(raw.split("\n", 1)[1])["log"]:
    m = re.match(r"Merge (5\.15\.\d+) into android13-5\.15-lts", c["message"])
    if m:
        print(c["commit"], m.group(1)); break
PYEOF
)
if [ -n "$LTS_MERGE" ]; then
  GKI_LTS_COMMIT="${LTS_MERGE%% *}"
  MOTO_SUB="v${LTS_MERGE##* }"
fi

SUSFS_KERNEL_VER=$(_curl "https://gitlab.com/simonpunk/susfs4ksu/-/raw/gki-android13-5.15/kernel_patches/include/linux/susfs.h" | awk -F'"' '/^#define SUSFS_VERSION / {print $2; exit}')
SUSFS_KERNEL_VER="${SUSFS_KERNEL_VER:-${PIN_SUSFS_KVER:-v2.4.0}}"

UPDATES=()
SHOULD_BUILD="false"

if [ "$MOTO_SUB" != "unknown" ] && [ "$MOTO_SUB" != "$PIN_MOTO" ]; then
  UPDATES+=("kernel-lts: ${PIN_MOTO} -> ${MOTO_SUB}")
  SHOULD_BUILD="true"
elif [ "$GKI_LTS_COMMIT" != "$PIN_GKI_LTS_COMMIT" ]; then
  UPDATES+=("gki-lts: ${PIN_GKI_LTS_COMMIT:0:9} -> ${GKI_LTS_COMMIT:0:9} (${MOTO_SUB})")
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
  echo "CHECK_MOTO_SUB=${MOTO_SUB}"
  echo "CHECK_MOTO_COMMIT=${PIN_MOTO_COMMIT}"
  echo "CHECK_GKI_LTS_BASE=${PIN_GKI_LTS_BASE}"
  echo "CHECK_GKI_LTS_COMMIT=${GKI_LTS_COMMIT}"
  echo "HAS_UPDATE=${HAS_UPDATE}"
  echo "SHOULD_BUILD=${SHOULD_BUILD}"
  echo "UPDATE_DETAIL<<EOF"
  echo "$UPDATE_DETAIL"
  echo "EOF"
} >> "${GITHUB_ENV:-/dev/null}"

echo "[OK] Source check complete (HAS_UPDATE=${HAS_UPDATE}, SHOULD_BUILD=${SHOULD_BUILD})"
