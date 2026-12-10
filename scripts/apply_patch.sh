#!/usr/bin/env bash
apply_patch() {
  local SRC="$1" NAME="$2" STRICT="${3:-0}"
  local TMP="/tmp/p_${NAME//[^a-zA-Z0-9]/_}"

  if [[ "$SRC" == http* ]]; then
    curl -LSs --fail "$SRC" -o "$TMP" 2>/dev/null || { echo "[SKIP] $NAME — download failed"; return 0; }
  else
    [ -f "$SRC" ] || { echo "[SKIP] $NAME — not found: $SRC"; return 0; }
    cp "$SRC" "$TMP"
  fi

  local missing=""
  while IFS= read -r line; do
    [[ "$line" =~ ^---\ a/([^[:space:]]+) ]] || continue
    local t="${BASH_REMATCH[1]}"
    [[ "$t" == "/dev/null" ]] && continue
    [ -f "$t" ] || missing="$missing $t"
  done < "$TMP"
  [ -n "$missing" ] && { echo "[SKIP] $NAME — missing:$missing"; rm -f "$TMP"; return 0; }

  # "already applied" = patch -R succeeds with the patch's exact base, i.e. the
  # hunks are really in the file (no fuzz tolerance on the reverse check).
  if patch -p1 --dry-run --reverse --fuzz=0 --quiet < "$TMP" 2>/dev/null; then
    echo "[SKIP] $NAME — already applied"
    rm -f "$TMP"; return 0
  fi
  if ! patch -p1 --dry-run --forward --fuzz=3 --quiet < "$TMP" 2>/dev/null; then
    echo "[FAIL] $NAME — hunks do not apply cleanly (context changed?)"
    rm -f "$TMP"
    [ "$STRICT" = "1" ] && return 1
    return 0
  fi

  if patch -p1 --forward --fuzz=3 < "$TMP"; then
    echo "[OK]  $NAME"
  else
    [ "$STRICT" = "1" ] && { echo "[FAIL] $NAME"; rm -f "$TMP"; return 1; }
    echo "[WARN] $NAME — skipped"
  fi
  rm -f "$TMP"
}
