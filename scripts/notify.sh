#!/usr/bin/env bash

MODE="${1:?usage: notify.sh <success|failure|check|variant-failure>}"
set -e
DRY_RUN="${DRY_RUN:-0}"

TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-${TELEGRAM_TOKEN:-${BOT_TOKEN:-}}}"
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-${CHAT_ID:-}}"
TELEGRAM_BOT_TOKEN="$(printf '%s' "$TELEGRAM_BOT_TOKEN" | tr -d '[:space:]')"
TELEGRAM_CHAT_ID="$(printf '%s' "$TELEGRAM_CHAT_ID" | tr -d '[:space:]')"
TELEGRAM_TOPIC_ID="$(printf '%s' "${TELEGRAM_TOPIC_ID:-}" | tr -d '[:space:]')"

if [ "${DRY_RUN:-0}" != "1" ] &&
   { [ -z "$TELEGRAM_BOT_TOKEN" ] || [ -z "$TELEGRAM_CHAT_ID" ]; }; then
  echo "[WARN] Telegram secrets not configured; skipping notification ($MODE)"
  exit 0
fi
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID/#-100-100/-100}"
[[ "$TELEGRAM_CHAT_ID" =~ ^[0-9]{10,}$ ]] && TELEGRAM_CHAT_ID="-100${TELEGRAM_CHAT_ID}"
echo "::add-mask::${TELEGRAM_BOT_TOKEN}"
echo "::add-mask::${TELEGRAM_CHAT_ID}"

_tg_check() {
  local LABEL="$1" RESP="$2"
  if printf '%s' "$RESP" | grep -q '"ok":true'; then
    echo "[OK] Telegram ${LABEL} sent"
  else
    echo "[ERROR] Telegram ${LABEL} failed: ${RESP}" >&2
    return 1
  fi
}

_tg_msg() {
  local RESP
  RESP=$(curl -sS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
    ${TELEGRAM_TOPIC_ID:+--data-urlencode "message_thread_id=${TELEGRAM_TOPIC_ID}"} \
    ${2:+--data-urlencode "reply_to_message_id=$2"} \
    --data-urlencode "text=$1" \
    -d parse_mode="HTML" \
    -d disable_web_page_preview=true)
  _tg_check "message" "$RESP"
}

_tg_photo() {
  local FILE="$1" CAPTION="$2" RESP
  [ -f "$FILE" ] || return 0
  RESP=$(curl -sS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendPhoto" \
    -F "chat_id=${TELEGRAM_CHAT_ID}" \
    ${TELEGRAM_TOPIC_ID:+-F "message_thread_id=${TELEGRAM_TOPIC_ID}"} \
    -F "photo=@${FILE}" \
    -F "caption=${CAPTION}" \
    -F parse_mode=HTML)
  _tg_check "photo" "$RESP" >&2 || return 1
  printf '%s' "$RESP" | jq -r '.result.message_id // empty' 2>/dev/null
}

_tg_doc() {
  local FILE="$1" CAPTION="$2" RESP
  [ -f "$FILE" ] || return 0
  [ "${DRY_RUN:-0}" = "1" ] && { echo "[DRY] would send document $(basename "$FILE")"; return 0; }
  RESP=$(curl -sS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendDocument" \
    -F "chat_id=${TELEGRAM_CHAT_ID}" \
    ${TELEGRAM_TOPIC_ID:+-F "message_thread_id=${TELEGRAM_TOPIC_ID}"} \
    -F "document=@${FILE}" \
    -F "caption=${CAPTION}")
  _tg_check "document ($(basename "$FILE"))" "$RESP"
}

if [ "$MODE" = "success" ]; then
  : "${RUN_URL:?}" "${RUN_NUMBER:?}" "${START_TIME:?}"
  : "${RELEASE_URL:-}" "${BUILD_TYPE:-stable}"

  SHORT_SHA="${SHA:0:9}"
  DURATION=$(( $(date +%s) - START_TIME ))
  DATE_STR=$(date -u +'%d/%m/%y')
  DISPLAY_SUSFS="${SUSFS_VERSION}"
  KERNEL_BASE="${KERNEL_VERSION:-${KERNEL_UNAME:-unknown}}"

  # Direct download links for every ZIP published in the release
  DOWNLOAD_BASE="${RELEASE_URL/\/tag\//\/download\/}"
  DOWNLOADS=""
  declare -A MODEL_LINKS=()
  for ZIP in ./release_zips/*.zip; do
    [ -f "$ZIP" ] || continue
    NAME=$(basename "$ZIP")
    MODEL=$(printf '%s' "$NAME" | grep -oE 'dm[123]q' | head -1)
    [ -n "$MODEL" ] || MODEL="all"
    case "$NAME" in
      *KSU-Next*) VARIANT="KSU-Next" ;;
      *Vanilla*)  VARIANT="Vanilla" ;;
      *)          VARIANT="AIO" ;;
    esac
    LINK="<a href='${DOWNLOAD_BASE}/${NAME}'>${VARIANT}</a>"
    MODEL_LINKS[$MODEL]="${MODEL_LINKS[$MODEL]:+${MODEL_LINKS[$MODEL]} | }${LINK}"
  done
  # Download links come from the ZIPs actually present in this release.
  MODELS="${DEVICE_MODELS:-dm1q dm2q dm3q}"
  for MODEL in $MODELS all; do
    [ -n "${MODEL_LINKS[$MODEL]:-}" ] || continue
    if [ "$MODEL" = "all" ]; then
      DOWNLOADS="${DOWNLOADS}• ${MODEL_LINKS[$MODEL]}"$'\n'
    else
      DOWNLOADS="${DOWNLOADS}• <b>${MODEL}</b>: ${MODEL_LINKS[$MODEL]}"$'\n'
    fi
  done
  [ -n "$DOWNLOADS" ] || DOWNLOADS="• <a href='${RELEASE_URL}'>Release page</a>"$'\n'


  SUSFS_KERNEL_VERSION=$(jq -r '.susfs_kernel_version // empty' sources/source-pins.json 2>/dev/null || true)
  SUSFS_KERNEL_VERSION="${SUSFS_KERNEL_VERSION:-$DISPLAY_SUSFS}"

  CHANGELOG="• Upstream kernel ${KERNEL_BASE}"$'\n'
  CHANGELOG="${CHANGELOG}• Integrate KernelSU-Next ${KSUN_TAG:-unknown}"$'\n'
  CHANGELOG="${CHANGELOG}• Integrate SusFS ${SUSFS_KERNEL_VERSION}"$'\n'
  CHANGELOG="${CHANGELOG}• Add Droidspaces support"$'\n'
  CHANGELOG="${CHANGELOG}• Add NTSync driver backport for Windows emulation"$'\n'
  CHANGELOG="${CHANGELOG}• Integrate Baseband-Guard LSM and LRNG"$'\n'
  CHANGELOG="${CHANGELOG}• Apply WildKernels memory, scheduler, F2FS, and network performance patches"$'\n'

  # Tags follow the branch and the variants actually built: rtwo publishes
  # dm1q/dm2q/dm3q (KSU-Next) and dmq ships only the Vanilla dmq build.
  if [ -n "${DEVICE_MODELS:-}" ]; then
    MODELS="$DEVICE_MODELS"
  else
    case "${GITHUB_REF_NAME:-${BRANCH:-}}" in
      dmq) MODELS="dmq" ;;
      rtwo|blume-rtwo) MODELS="dm1q dm2q dm3q" ;;
      *) MODELS="" ;;
    esac
    [ -n "$MODELS" ] || MODELS="dm1q dm2q dm3q"
  fi
  MODEL_LIST=""
  for MODEL in $MODELS; do
    MODEL_LIST="${MODEL_LIST}${MODEL_LIST:+, }${MODEL}"
  done
  [ "$BUILD_TYPE" = "testing" ] && MODEL_LIST="testing"
  MSG="#Blume #Kernel #SM8550 #${MODEL_LIST}"
  MSG="${MSG}<b>Updated:</b> <i>${DATE_STR}</i>"$'\n'
  MSG="${MSG}<b><i>▪️</i></b> Download:"$'\n'"${DOWNLOADS}"
  MSG="${MSG}<b><i>▪️</i></b> <a href='${RELEASE_URL}'>Release</a> | <a href='${RUN_URL}'>Logs</a>"$'\n\n'
  MSG="${MSG}<b>Changelog:</b>"$'\n'"${CHANGELOG}"$'\n'
  MSG="${MSG}<b>Features:</b>"$'\n'
  MSG="${MSG}• <a href='${KSUN_MANAGER_URL}'>KernelSU-Next</a> (${KSUN_TAG:-unknown})"$'\n'
  MSG="${MSG}• <a href='${SUSFS_MODULE_URL}'>SuSFS</a> (${SUSFS_KERNEL_VERSION})"$'\n'
  MSG="${MSG}• <a href='https://github.com/ravindu644/Droidspaces-OSS/releases/download/v7.3.0/Droidspaces-universal-v7.3.0-7bf4efab.apk'>Droidspaces</a>"$'\n'
  MSG="${MSG}• BBRv3 (default), BBR, BIC, Westwood"$'\n'
  MSG="${MSG}• BBG (KSU-Next variant)"$'\n'
  MSG="${MSG}• BORE scheduler, NTSync, LRNG"$'\n'
  MSG="${MSG}• Neutron Clang + Thin LTO"$'\n\n'
  MSG="${MSG}<b>Notes:</b>"$'\n'
  MSG="${MSG}• Supports Android 13–17"$'\n'
  MSG="${MSG}• AOSP / LineageOS-based ROMs"$'\n'
  MSG="${MSG}• Flash the ZIP matching your exact model"$'\n\n'
  MSG="${MSG}<b>Credits:</b>"$'\n'
  MSG="${MSG}• KernelSU-Next · SUSFS · AnyKernel3"$'\n\n'
  MSG="${MSG}<b>By</b> <a href='https://github.com/${GITHUB_REPOSITORY}'>Blume-kernel</a> · run #${RUN_NUMBER} · $((DURATION/60))m $((DURATION%60))s"

  # Attachments first, then the banner, then the post as a reply to the banner
  for ZIP in ./release_zips/*.zip; do
    [ -f "$ZIP" ] || continue
    SIZE_MB=$(echo "scale=2; $(stat -c%s "$ZIP") / 1024 / 1024" | bc | sed 's/^\./0./')
    _tg_doc "$ZIP" "📦 $(basename "$ZIP") — ${SIZE_MB} MB"
  done

  if [ -n "${LOG_AUDIT_ZIP:-}" ] && [ -f "$LOG_AUDIT_ZIP" ]; then
    if (( $(echo "${LOG_AUDIT_SIZE_MB:-0} < 45" | bc -l) )); then
      _tg_doc "$LOG_AUDIT_ZIP" "📋 $(basename "$LOG_AUDIT_ZIP") — ${LOG_AUDIT_SIZE_MB} MB"
    else
      _tg_msg "📋 Log too large (${LOG_AUDIT_SIZE_MB} MB) — grab it from <a href='${RELEASE_URL}'>the release</a>."
    fi
  fi

  BANNER_FILE="${BANNER_FILE:-./assets/banner.png}"
  [ -f "$BANNER_FILE" ] || BANNER_FILE=""
  # Telegram photo captions are limited to 1024 characters (tags excluded)
  CAPTION_LEN=$(printf '%s' "$MSG" | sed -E 's/<[^>]*>//g' | wc -m)
  if [ -n "$BANNER_FILE" ] && [ "$CAPTION_LEN" -le 1024 ]; then
    # Banner and full post in a single message
    _tg_photo "$BANNER_FILE" "$MSG" || _tg_msg "$MSG"
  else
    # Caption too long or no banner: banner first, post as a reply
    PHOTO_MSG_ID=""
    if [ -n "$BANNER_FILE" ]; then
      PHOTO_MSG_ID=$(_tg_photo "$BANNER_FILE" "🖼️ <b>Blume Kernel | ${KERNEL_BASE}</b>") || true
    fi
    _tg_msg "$MSG" "$PHOTO_MSG_ID"
  fi
elif [ "$MODE" = "failure" ]; then
  : "${RUN_URL:?}" "${RUN_NUMBER:?}"
  STATUS="${BUILD_STATUS:-failed}"
  [ "$STATUS" = "cancelled" ] && { ICON="⚠️"; LABEL="Cancelled"; } || { ICON="❌"; LABEL="Build failed"; }
  MSG="<b>${ICON} ${LABEL}</b>"$'\n\n'
  MSG="${MSG}<b>🔄</b> Blume-kernel (Samsung SM8550) · run #${RUN_NUMBER}"$'\n'
  MSG="${MSG}<b>🕐</b> $(date -u +'%Y-%m-%d %H:%M UTC')"$'\n'
  MSG="${MSG}<b>🔗</b> <a href='${RUN_URL}'>Logs</a>"
  _tg_msg "$MSG"
elif [ "$MODE" = "check" ]; then
  : "${RUN_URL:?}"
  DISPLAY_SUSFS_TAG="${CHECK_SUSFS_TAG:-?}"
  [ "${HAS_UPDATE:-false}" = "true" ] && STATUS_LINE="<b>🆕 Updates available</b>" || STATUS_LINE="<b>✅ All sources up to date</b>"
  MSG="<b>🔍 Source update check</b>"$'\n\n'
  MSG="${MSG}${STATUS_LINE}"$'\n\n'
  MSG="${MSG}<b>Samsung SM8550:</b> <code>${CHECK_SAMSUNG_COMMIT:0:9}</code> (<code>${CHECK_SAMSUNG_SUB:-?}</code>)"$'\n'
  BASE_SHORT="${CHECK_GKI_LTS_BASE:0:9}"
  [ -n "$BASE_SHORT" ] || BASE_SHORT="?"
  MSG="${MSG}<b>LTS base:</b> <code>${BASE_SHORT}</code> (tree <code>${CHECK_SAMSUNG_TREE_SUB:-?}</code>)"$'\n'
  MSG="${MSG}<b>KSU-Next:</b> <code>${CHECK_KSUN_TAG:-?}</code>"$'\n'
  MSG="${MSG}<b>WildKernels:</b> <code>${CHECK_WILDKERNELS_COMMIT:0:9}</code>"$'\n'
  MSG="${MSG}<b>SUSFS:</b> <code>${DISPLAY_SUSFS_TAG}</code>"$'\n'
  if [ "${HAS_UPDATE:-false}" = "true" ] && [ -n "${UPDATE_DETAIL:-}" ]; then
    MSG="${MSG}"$'\n'"<b>Changes:</b>"$'\n'
    while IFS= read -r LINE; do
      [ -z "$LINE" ] || MSG="${MSG}▸ ${LINE}"$'\n'
    done <<< "$UPDATE_DETAIL"
  fi
  MSG="${MSG}"$'\n\n'"<b>🔗</b> <a href='${RUN_URL}'>Run details</a>"
  _tg_msg "$MSG"
elif [ "$MODE" = "variant-failure" ]; then
  : "${RUN_URL:?}" "${RUN_NUMBER:?}" "${VARIANT:?}"
  LOG_FILE="/tmp/build_${SOURCE_TYPE:-samsung}_${DEVICE_MODEL:-sm8550}.log"
  [ -f "$LOG_FILE" ] || LOG_FILE="/tmp/build_${SOURCE_TYPE:-samsung}.log"
  ERRORS=""
  if [ -f "$LOG_FILE" ]; then
    ERRORS=$(grep -E " error:" "$LOG_FILE" | sed 's|.*/kernel_src/||; s/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g' | awk '!seen[$0]++' | tail -20 | head -c 1800)
  fi
  [ "$BUILD_TYPE" = "testing" ] && TYPE_ICON="🧪" || TYPE_ICON="🔨"
  MSG="<b>❌ Build failed — ${VARIANT}</b>"$'\n\n'
  MSG="${MSG}<b>${TYPE_ICON}</b> ${BUILD_TYPE:-stable} · run #${RUN_NUMBER}"$'\n'
  MSG="${MSG}<b>🕐</b> $(date -u +'%H:%M UTC')"$'\n'
  MSG="${MSG}<b>🔗</b> <a href='${RUN_URL}'>Logs</a>"
  if [ -n "$ERRORS" ]; then
    MSG="${MSG}"$'\n\n'"<b>Errors:</b>"$'\n'"<pre>${ERRORS}</pre>"
  fi
  _tg_msg "$MSG"
else
  echo "[ERROR] Unknown mode: $MODE"
  exit 1
fi
