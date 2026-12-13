#!/usr/bin/env bash
set -e

: "${BUILD_TYPE:-stable}"

mkdir -p ./audit_logs

gh api /repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/jobs \
  --jq '.jobs[] | select(.name | test("Blume-kernel")) | [.id, .name] | @tsv' \
  > /tmp/build_jobs.tsv

_clean_log() {
  sed 's/^[0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}T[0-9]\{2\}:[0-9]\{2\}:[0-9]\{2\}\.[0-9]*Z //' \
  | sed 's/\x1b\[[0-9;]*[mGKHF]//g; s/\x1b(B//g' \
  | sed '/^##\[group\]/d; /^##\[endgroup\]/d'
}

while IFS=$'\t' read -r JOB_ID JOB_NAME; do
  SAFE=$(echo "$JOB_NAME" | sed 's|.* / ||' | sed 's/[^a-zA-Z0-9._-]/_/g' | sed 's/__*/_/g; s/^_//; s/_$//')
  if gh api /repos/${GITHUB_REPOSITORY}/actions/jobs/${JOB_ID}/logs > "/tmp/raw_${JOB_ID}.log" 2>/dev/null && [ -s "/tmp/raw_${JOB_ID}.log" ]; then
    _clean_log < "/tmp/raw_${JOB_ID}.log" > "./audit_logs/${SAFE}.log"
    rm -f "/tmp/raw_${JOB_ID}.log"
  else
    echo "[WARN] could not fetch: $JOB_NAME" > "./audit_logs/${SAFE}.log"
  fi
done < /tmp/build_jobs.tsv

cat > ./audit_logs/00_run_info.txt << RUNINFO
Run    : #${GITHUB_RUN_NUMBER}
Repo   : ${GITHUB_REPOSITORY}
SHA    : ${GITHUB_SHA}
Date   : $(date -u +'%Y-%m-%d %H:%M:%S UTC')
Type   : ${BUILD_TYPE}
URL    : https://github.com/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}
RUNINFO

[ "$BUILD_TYPE" = "testing" ] && SUFFIX="-testing" || SUFFIX=""
LOG_ZIP="build-audit-logs-$(date +'%Y-%m')${SUFFIX}.zip"
zip -r9 "$LOG_ZIP" audit_logs/
LOG_SIZE_MB=$(echo "scale=2; $(stat -c%s "$LOG_ZIP") / 1024 / 1024" | bc | sed 's/^\./0./')

echo "LOG_AUDIT_ZIP=$LOG_ZIP"         >> "${GITHUB_ENV:-/dev/null}"
echo "LOG_AUDIT_SIZE_MB=$LOG_SIZE_MB" >> "${GITHUB_ENV:-/dev/null}"
echo "[OK] Audit log: $LOG_ZIP ($LOG_SIZE_MB MB)"
