#!/usr/bin/env bash
# Shared helpers to resolve Google android13-5.15-lts commits/versions.
# This file is meant to be sourced, not executed.

: "${LTS_GITILES:=https://android.googlesource.com/kernel/common}"
: "${LTS_BRANCH:=android13-5.15-lts}"

# Parse VERSION/PATCHLEVEL/SUBLEVEL from stdin into vX.Y.Z.
_parse_makefile_version() {
  awk -F' *= *' '/^VERSION / {v=$2} /^PATCHLEVEL / {p=$2} /^SUBLEVEL / {s=$2} END {if (v && p && s) print "v"v"."p"."s}'
}

# Read the version from a local Makefile.
_makefile_version() {
  _parse_makefile_version < "$1"
}

# Fetch the kernel version a given Google LTS commit builds.
_lts_version_of() {
  local b64
  b64=$(curl -sfL --retry 3 --retry-delay 5 "${LTS_GITILES}/+/$1/Makefile?format=TEXT") || return 1
  [ -n "$b64" ] || return 1
  printf '%s' "$b64" | base64 -d 2>/dev/null | _parse_makefile_version
}

# Find the LTS commit that merged a specific stable version into the LTS branch.
_lts_commit_for_version() {
  local version="$1"
  local want="Merge ${version#v} into ${LTS_BRANCH}"
  local start="" page=0 max_pages="${2:-10}" raw commit
  while [ "$page" -lt "$max_pages" ]; do
    if [ -z "$start" ]; then
      raw=$(curl -sfL --retry 3 --retry-delay 5 "${LTS_GITILES}/+log/refs/heads/${LTS_BRANCH}?format=JSON&n=1000") || return 1
    else
      raw=$(curl -sfL --retry 3 --retry-delay 5 "${LTS_GITILES}/+log/refs/heads/${LTS_BRANCH}?format=JSON&n=1000&s=${start}") || return 1
    fi
    commit=$(printf '%s' "$raw" | sed '1d' | WANT="$want" python3 -c '
import json, os, sys
want = os.environ["WANT"]
data = json.load(sys.stdin)
for c in data.get("log", []):
    if c.get("message", "").splitlines()[0].strip() == want:
        print(c["commit"])
        break
else:
    print("")
' 2>/dev/null) || return 1
    if [ -n "$commit" ]; then printf '%s\n' "$commit"; return 0; fi
    start=$(printf '%s' "$raw" | sed '1d' | python3 -c 'import json, sys; print(json.load(sys.stdin).get("next", ""))' 2>/dev/null) || start=""
    [ -n "$start" ] || return 1
    page=$((page + 1))
  done
  return 1
}

# v5.15.227 -> comparable integer.
_version_num() {
  local version="${1#v}"
  echo "$version" | awk -F. 'NF >= 3 { printf "%d\n", $1 * 1000000 + $2 * 1000 + $3 }'
}
