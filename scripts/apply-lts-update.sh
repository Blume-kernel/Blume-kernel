#!/usr/bin/env bash
set -e

: "${KERNEL_SRC:?}"
: "${WORK_DIR:=$GITHUB_WORKSPACE}"

PINS_FILE="${WORK_DIR}/sources/source-pins.json"
[ -f "$PINS_FILE" ] || { echo "[SKIP] No source-pins.json found"; exit 0; }

. "$(dirname "$0")/lts-resolve.sh"

TARGET_SUB=$(jq -r '.samsung_sublevel // ""' "$PINS_FILE")
PIN_BASE_LTS=$(jq -r '.gki_lts_base_commit // "56b6e17ad4b1ae9c93ee3935bff5ffe3ed378568"' "$PINS_FILE")
TARGET_LTS=$(jq -r '.gki_lts_commit // ""' "$PINS_FILE")

cd "$KERNEL_SRC"

CUR_VER=$(_makefile_version Makefile)
echo "[LTS] Base kernel version: ${CUR_VER:-unknown} | Target: ${TARGET_SUB:-none}"

if [ -z "$TARGET_LTS" ] || [ "$TARGET_LTS" = "null" ] || [ "$TARGET_LTS" = "$PIN_BASE_LTS" ]; then
  echo "[LTS] No target LTS commit pinned; nothing to apply"
  exit 0
fi

CUR_NUM=$(_version_num "$CUR_VER")
TGT_NUM=$(_version_num "$TARGET_SUB")
if [ -n "$CUR_NUM" ] && [ -n "$TGT_NUM" ] && [ "$CUR_NUM" -ge "$TGT_NUM" ]; then
  echo "[LTS] Kernel ${CUR_VER} is already at or ahead of target ${TARGET_SUB}; nothing to apply"
  exit 0
fi

# Derive the diff base from the version actually checked out in the Samsung tree.
# This prevents a vendor branch bump (e.g. 5.15.220 -> 5.15.223) from replaying
# patches that are already merged when the pinned base commit is stale.
BASE_LTS=""
PIN_BASE_VER=$(_lts_version_of "$PIN_BASE_LTS" || true)
if [ "$PIN_BASE_VER" = "$CUR_VER" ]; then
  BASE_LTS="$PIN_BASE_LTS"
else
  echo "[LTS] Pinned base ${PIN_BASE_LTS:0:12} is ${PIN_BASE_VER:-unknown}, tree is ${CUR_VER:-unknown}; resolving matching LTS base ..."
  BASE_LTS=$(_lts_commit_for_version "$CUR_VER" || true)
  if [ -n "$BASE_LTS" ]; then
    echo "[LTS] Derived base commit for ${CUR_VER}: ${BASE_LTS:0:12}"
  else
    echo "[WARN] Could not derive an LTS base for ${CUR_VER}; falling back to pin ${PIN_BASE_LTS:0:12}"
    BASE_LTS="$PIN_BASE_LTS"
  fi
fi

if [ "$BASE_LTS" = "$TARGET_LTS" ]; then
  echo "[LTS] Base and target commits match (${BASE_LTS:0:12}); nothing to apply"
  exit 0
fi

PATCH_B64="/tmp/gki_lts_diff.b64"
PATCH_RAW="/tmp/gki_lts_diff.patch"
rm -f "$PATCH_B64" "$PATCH_RAW"

DIFF_URL="${LTS_GITILES}/+diff/${BASE_LTS}..${TARGET_LTS}?format=TEXT"
echo "[LTS] Fetching Google ${LTS_BRANCH} diff (${BASE_LTS:0:12}..${TARGET_LTS:0:12}) ..."
curl -sfL --retry 3 --retry-delay 5 -o "$PATCH_B64" "$DIFF_URL"
base64 -d "$PATCH_B64" > "$PATCH_RAW"
rm -f "$PATCH_B64"

[ -s "$PATCH_RAW" ] || { echo "[ERROR] Empty LTS diff downloaded"; exit 1; }

python3 - "$PATCH_RAW" "$TARGET_SUB" <<'PY'
import os, re, subprocess, sys

patch_path, target_sub = sys.argv[1], sys.argv[2]
data = open(patch_path, "rb").read()

chunks = re.split(b"(?=^diff --git )", data, flags=re.M)
applied = already = skipped = failed = 0

def _run(args, chunk):
    return subprocess.run(
        args,
        input=chunk,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )

for chunk in chunks:
    if not chunk.startswith(b"diff --git "):
        continue
    m_old = re.search(rb"^--- (?:a/(\S+)|(/dev/null))", chunk, flags=re.M)
    m_new = re.search(rb"^\+\+\+ (?:b/(\S+)|(/dev/null))", chunk, flags=re.M)
    old_f = m_old.group(1).decode("utf-8", "replace") if (m_old and m_old.group(1)) else None
    new_f = m_new.group(1).decode("utf-8", "replace") if (m_new and m_new.group(1)) else None

    # Skip Documentation/selftests/gitignore churn that does not affect the kernel Image
    target_f = new_f or old_f or ""
    if target_f.startswith(("Documentation/", "tools/testing/selftests/")) or target_f == ".gitignore":
        skipped += 1
        continue

    if old_f and not os.path.exists(old_f):
        skipped += 1
        continue

    if _run(["patch", "-p1", "--dry-run", "--forward", "--batch", "--fuzz=3"], chunk).returncode == 0:
        if _run(["patch", "-p1", "--forward", "--batch", "--fuzz=3"], chunk).returncode == 0:
            applied += 1
        else:
            failed += 1
            print(f"[LTS-SKIP] conflict in {target_f}")
    elif _run(["patch", "-p1", "--dry-run", "--reverse", "--forward", "--batch", "--fuzz=3"], chunk).returncode == 0:
        # Change is already present in the vendor tree (e.g. branch bump).
        already += 1
    else:
        failed += 1
        print(f"[LTS-SKIP] conflict in {target_f}")

# Only bump the localversion SUBLEVEL when the tree actually received the target changes.
if applied + already > 0:
    m_sub = re.match(r"^v?\d+\.\d+\.(\d+)$", target_sub.strip())
    if m_sub:
        sub = m_sub.group(1)
        mk = open("Makefile", "r", encoding="utf-8", errors="replace").read()
        mk_new = re.sub(r"^SUBLEVEL\s*=\s*\d+", f"SUBLEVEL = {sub}", mk, count=1, flags=re.M)
        if mk_new != mk:
            open("Makefile", "w", encoding="utf-8").write(mk_new)
else:
    print("[LTS] No target changes applied; leaving Makefile SUBLEVEL unchanged")

print(f"[LTS] Applied {applied} file diffs, already present {already}, skipped {skipped}, conflicts {failed}")
PY

rm -f "$PATCH_RAW"

# Clean any .orig / .rej files so setlocalversion never marks the tree -dirty
find . \( -name "*.orig" -o -name "*.rej" \) -delete
git add -A
if ! git diff --cached --quiet; then
  git -c user.name="Blume CI" -c user.email="ci@blume-kernel.local" -c commit.gpgsign=false \
    commit -q -m "Merge android13-5.15-lts ${TARGET_SUB} (${TARGET_LTS:0:12})"
fi

NEW_VER=$(awk -F' *= *' '/^VERSION / {v=$2} /^PATCHLEVEL / {p=$2} /^SUBLEVEL / {s=$2} END {if (v && p && s) print "v"v"."p"."s}' Makefile)
echo "[OK] Kernel updated to ${NEW_VER}"
