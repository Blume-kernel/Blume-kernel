#!/usr/bin/env bash
# Unit-style tests for scripts/lts-resolve.sh. No network access: curl is stubbed.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# shellcheck source=../scripts/lts-resolve.sh
. "$ROOT/scripts/lts-resolve.sh"

# ----- fixtures -----
MK_220=$'VERSION = 5\nPATCHLEVEL = 15\nSUBLEVEL = 220\nEXTRAVERSION =\n'
MK_223=$'VERSION = 5\nPATCHLEVEL = 15\nSUBLEVEL = 223\nEXTRAVERSION =\n'

BASE_COMMIT="1111111111111111111111111111111111111111"
BUMP_COMMIT="2222222222222222222222222222222222222222"
OTHER_COMMIT="8888888888888888888888888888888888888888"
PAGE_NEXT="4444444444444444444444444444444444444444"
MERGE_227="3333333333333333333333333333333333333333"

# Stub curl so the resolver never touches the network.
curl() {
  local url="" arg
  for arg in "$@"; do
    case "$arg" in
      http://* | https://*) url="$arg" ;;
    esac
  done

  case "$url" in
    *"/+/${BASE_COMMIT}/Makefile?format=TEXT")
      printf '%s' "$MK_220" | base64
      ;;
    *"/+/${BUMP_COMMIT}/Makefile?format=TEXT")
      printf '%s' "$MK_223" | base64
      ;;
    *"+log/refs/heads/${LTS_BRANCH}?format=JSON&n=1000&s=${PAGE_NEXT}")
      printf ")]}'\n"
      printf '{"log":[{"commit":"%s","message":"Merge 5.15.227 into %s\\n\\nMerge tag.\\n"}],"next":""}\n' \
        "$MERGE_227" "$LTS_BRANCH"
      ;;
    *"+log/refs/heads/${LTS_BRANCH}?format=JSON&n=1000")
      printf ")]}'\n"
      printf '{"log":[{"commit":"%s","message":"UPSTREAM: some driver fix\\n"}],"next":"%s"}\n' \
        "$OTHER_COMMIT" "$PAGE_NEXT"
      ;;
    *)
      return 1
      ;;
  esac
}

# ----- harness -----
FAILS=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; FAILS=$((FAILS + 1)); }
assert_eq() {
  local desc="$1" want="$2" got="$3"
  if [ "$want" = "$got" ]; then
    pass "$desc"
  else
    fail "$desc (want '$want', got '$got')"
  fi
}

# ----- tests -----
assert_eq "_parse_makefile_version parses a Makefile stream" "v5.15.220" \
  "$(printf '%s' "$MK_220" | _parse_makefile_version)"

tmp_mk="$(mktemp)"
printf '%s' "$MK_223" > "$tmp_mk"
assert_eq "_makefile_version reads a local Makefile" "v5.15.223" \
  "$(_makefile_version "$tmp_mk")"
rm -f "$tmp_mk"

assert_eq "_lts_version_of decodes a commit Makefile" "v5.15.220" \
  "$(_lts_version_of "$BASE_COMMIT")"

if _lts_version_of "deadbeef" >/dev/null 2>&1; then
  fail "_lts_version_of fails on an unavailable commit"
else
  pass "_lts_version_of fails on an unavailable commit"
fi

assert_eq "_lts_commit_for_version finds the merge across log pages" "$MERGE_227" \
  "$(_lts_commit_for_version v5.15.227)"

if _lts_commit_for_version v5.15.200 >/dev/null 2>&1; then
  fail "_lts_commit_for_version fails when the version is absent"
else
  pass "_lts_commit_for_version fails when the version is absent"
fi

assert_eq "_version_num encodes v5.15.220" "5015220" "$(_version_num v5.15.220)"
assert_eq "_version_num accepts a version without the v prefix" "5015220" "$(_version_num 5.15.220)"

cur="$(_version_num v5.15.220)"
tgt="$(_version_num v5.15.227)"
if [ -n "$cur" ] && [ -n "$tgt" ] && [ "$cur" -lt "$tgt" ]; then
  pass "_version_num orders 5.15.220 before 5.15.227"
else
  fail "_version_num orders 5.15.220 before 5.15.227 (cur='$cur', tgt='$tgt')"
fi

# ----- summary -----
if [ "$FAILS" -ne 0 ]; then
  printf '\n%d test(s) failed\n' "$FAILS" >&2
  exit 1
fi
printf '\nall tests passed\n'
