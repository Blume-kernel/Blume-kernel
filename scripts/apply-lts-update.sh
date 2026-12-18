#!/usr/bin/env bash
# Apply the android13-5.15-lts delta (Google ACK) on top of the Moto kernel source.
#
# Pins (sources/source-pins.json):
#   lts_target_sublevel  e.g. "v5.15.227"   (falls back to moto_sublevel for compat)
#   gki_lts_base_commit  optional; auto-resolved from the CURRENT Makefile sublevel
#   gki_lts_commit       optional; auto-resolved to "Merge 5.15.<target> into android13-5.15-lts"
#
# Env knobs:
#   LTS_BRANCH         (default android13-5.15-lts)
#   LTS_FUZZ           (default 1)   patch fuzz factor; 3 is unsafe
#   LTS_STRICT         (default 1)   fail the job if any file diff conflicts
#   LTS_ALLOW_PARTIAL  (default 0)   bump SUBLEVEL even with conflicts (not recommended)
set -euo pipefail

: "${KERNEL_SRC:?}"
: "${WORK_DIR:=${GITHUB_WORKSPACE:-$PWD}}"
LTS_BRANCH="${LTS_BRANCH:-android13-5.15-lts}"
LTS_FUZZ="${LTS_FUZZ:-1}"
LTS_STRICT="${LTS_STRICT:-1}"
LTS_ALLOW_PARTIAL="${LTS_ALLOW_PARTIAL:-0}"
GITILES="https://android.googlesource.com/kernel/common"
CONFLICT_DIR="${WORK_DIR}/lts-conflicts"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"

PINS_FILE="${WORK_DIR}/sources/source-pins.json"
[ -f "$PINS_FILE" ] || { echo "[SKIP] No source-pins.json found"; exit 0; }

pin() { jq -r "$1 // \"\"" "$PINS_FILE"; }
TARGET_SUB=$(pin '.lts_target_sublevel')
[ -n "$TARGET_SUB" ] || TARGET_SUB=$(pin '.moto_sublevel')
BASE_LTS=$(pin '.gki_lts_base_commit')
TARGET_LTS=$(pin '.gki_lts_commit')

cd "$KERNEL_SRC"

kver() { awk -F' *= *' '/^VERSION /{v=$2} /^PATCHLEVEL /{p=$2} /^SUBLEVEL /{s=$2} END{if(v&&p&&s)print "v"v"."p"."s}' Makefile; }
CUR_VER=$(kver)
echo "[LTS] Source version: ${CUR_VER:-unknown} | Target: ${TARGET_SUB:-none}"

if [ -z "$TARGET_SUB" ] || [ "$CUR_VER" = "$TARGET_SUB" ]; then
  echo "[LTS] Already at target; nothing to apply"
  exit 0
fi

# Find "Merge 5.15.N into <branch>" on the Gitiles log (paginates up to 5 pages).
resolve_merge() {
  python3 - "$GITILES" "$LTS_BRANCH" "$1" <<'PY'
import json, sys, urllib.request
base, branch, ver = sys.argv[1], sys.argv[2], sys.argv[3].lstrip("v")
want = f"Merge {ver} into {branch}"
url = f"{base}/+log/refs/heads/{branch}?format=JSON&n=1000"
for _ in range(5):
    raw = urllib.request.urlopen(url, timeout=60).read().decode()
    data = json.loads(raw.split("\n", 1)[1])
    for c in data["log"]:
        if c["message"].startswith(want):
            print(c["commit"]); sys.exit(0)
    if "next" not in data: break
    url = f"{base}/+log/{data['next']}?format=JSON&n=1000"
sys.exit(1)
PY
}

AUTO_BASE=$(resolve_merge "$CUR_VER" || true)
AUTO_TARGET=$(resolve_merge "$TARGET_SUB" || true)

if [ -n "$AUTO_BASE" ] && [ -n "$BASE_LTS" ] && [ "$AUTO_BASE" != "$BASE_LTS" ]; then
  echo "::warning::gki_lts_base_commit (${BASE_LTS:0:12}) is not the ${CUR_VER} merge (${AUTO_BASE:0:12}); using the auto-resolved base"
fi
[ -n "$AUTO_BASE" ] && BASE_LTS="$AUTO_BASE"
if [ -n "$AUTO_TARGET" ] && [ -n "$TARGET_LTS" ] && [ "$AUTO_TARGET" != "$TARGET_LTS" ]; then
  echo "::warning::gki_lts_commit (${TARGET_LTS:0:12}) is not the ${TARGET_SUB} merge (${AUTO_TARGET:0:12}); pinned commit kept (contains extra post-merge commits)"
fi
[ -n "$TARGET_LTS" ] || TARGET_LTS="$AUTO_TARGET"

[ -n "$BASE_LTS" ]   || { echo "[ERROR] Could not resolve LTS base for ${CUR_VER}"; exit 1; }
[ -n "$TARGET_LTS" ] || { echo "[ERROR] Could not resolve LTS target for ${TARGET_SUB}"; exit 1; }

PATCH_RAW="$(mktemp)"
trap 'rm -f "$PATCH_RAW"' EXIT
echo "[LTS] Fetching ${LTS_BRANCH} diff ${BASE_LTS:0:12}..${TARGET_LTS:0:12}"
curl -sfL --retry 3 --retry-delay 5 "${GITILES}/+diff/${BASE_LTS}..${TARGET_LTS}?format=TEXT" | base64 -d > "$PATCH_RAW"
[ -s "$PATCH_RAW" ] || { echo "[ERROR] Empty LTS diff downloaded"; exit 1; }

rm -rf "$CONFLICT_DIR"; mkdir -p "$CONFLICT_DIR"

set +e
python3 - "$PATCH_RAW" "$LTS_FUZZ" "$CONFLICT_DIR" <<'PY'
import os, re, subprocess, sys
patch_path, fuzz, cdir = sys.argv[1], sys.argv[2], sys.argv[3]
data = open(patch_path, "rb").read()
chunks = re.split(rb"(?=^diff --git )", data, flags=re.M)
st = {"applied": 0, "already": 0, "skipped": 0, "missing": 0, "conflict": 0}
conflicts, missing = [], []

def run(args, chunk):
    return subprocess.run(["patch", "-p1", "--batch", f"--fuzz={fuzz}"] + args,
                          input=chunk, capture_output=True).returncode == 0

for chunk in chunks:
    if not chunk.startswith(b"diff --git "):
        continue
    mo = re.search(rb"^--- (?:a/(\S+)|/dev/null)", chunk, flags=re.M)
    mn = re.search(rb"^\+\+\+ (?:b/(\S+)|/dev/null)", chunk, flags=re.M)
    old_f = mo.group(1).decode(errors="replace") if mo and mo.group(1) else None
    new_f = mn.group(1).decode(errors="replace") if mn and mn.group(1) else None
    f = new_f or old_f or ""
    if f.startswith(("Documentation/", "tools/testing/selftests/")) or f == ".gitignore":
        st["skipped"] += 1; continue
    if old_f and not os.path.exists(old_f):
        st["missing"] += 1; missing.append(f); continue
    if run(["--dry-run", "--forward"], chunk):
        if run(["--forward"], chunk):
            st["applied"] += 1; continue
    elif run(["--dry-run", "-R"], chunk):
        st["already"] += 1; continue
    st["conflict"] += 1; conflicts.append(f)
    open(os.path.join(cdir, f.replace("/", "__") + ".patch"), "wb").write(chunk)
    print(f"[LTS-CONFLICT] {f}")

open(os.path.join(cdir, "conflicts.txt"), "w").write("\n".join(conflicts) + "\n")
open(os.path.join(cdir, "missing.txt"), "w").write("\n".join(missing) + "\n")
print("[LTS] " + ", ".join(f"{k}={v}" for k, v in st.items()))
sys.exit(3 if st["conflict"] else 0)
PY
RC=$?
set -e
[ "$RC" -eq 0 ] || [ "$RC" -eq 3 ] || { echo "[ERROR] patch engine crashed (rc=$RC)"; exit 1; }

find . \( -name "*.orig" -o -name "*.rej" \) -delete
N_CONF=$(grep -c . "$CONFLICT_DIR/conflicts.txt" || true)
N_MISS=$(grep -c . "$CONFLICT_DIR/missing.txt" || true)

{
  echo "## LTS ${CUR_VER} → ${TARGET_SUB}"
  echo "Range: \`${BASE_LTS:0:12}..${TARGET_LTS:0:12}\` — conflicts: **${N_CONF}**, missing files: ${N_MISS}"
  if [ "$N_CONF" -gt 0 ]; then
    echo; echo "<details><summary>Conflicting files</summary>"; echo
    sed 's/^/- `/; s/$/`/' "$CONFLICT_DIR/conflicts.txt"; echo "</details>"
  fi
} >> "$SUMMARY"

if [ "$N_CONF" -eq 0 ] || [ "$LTS_ALLOW_PARTIAL" = "1" ]; then
  SUB="${TARGET_SUB##*.}"
  sed -i -E "0,/^SUBLEVEL\s*=.*/s//SUBLEVEL = ${SUB}/" Makefile
else
  echo "::warning::SUBLEVEL left at ${CUR_VER}: ${N_CONF} conflicts unresolved"
fi

git add -A
if ! git diff --cached --quiet; then
  git -c user.name="Blume CI" -c user.email="ci@blume-kernel.local" -c commit.gpgsign=false \
    commit -q -m "Merge ${LTS_BRANCH} ${TARGET_SUB} (${TARGET_LTS:0:12})"
fi
echo "[OK] Kernel now reports $(kver)"

if [ "$N_CONF" -gt 0 ] && [ "$LTS_STRICT" = "1" ]; then
  echo "::error::${N_CONF} LTS file diffs conflict — see the lts-conflicts artifact"
  exit 1
fi
